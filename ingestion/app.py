"""Document ingestion API: PDF text extraction, OCR fallback, conservative MCQ parsing."""
import io, re, os
from typing import Optional
import fitz
import pytesseract
import requests
from PIL import Image
from fastapi import FastAPI, HTTPException
from pydantic import BaseModel, HttpUrl

app = FastAPI(title="ExamDesk ingestion", version="1.0.0")
SUPABASE_URL=os.getenv("SUPABASE_URL","").rstrip("/")
SUPABASE_SERVICE_ROLE_KEY=os.getenv("SUPABASE_SERVICE_ROLE_KEY","")

def supabase_headers():
    if not SUPABASE_URL or not SUPABASE_SERVICE_ROLE_KEY:
        raise RuntimeError("Set SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY on the ingestion server")
    return {"apikey":SUPABASE_SERVICE_ROLE_KEY,"Authorization":f"Bearer {SUPABASE_SERVICE_ROLE_KEY}","Content-Type":"application/json","Prefer":"return=representation"}

def persist_questions(paper_id: str, questions: list):
    headers=supabase_headers()
    base=f"{SUPABASE_URL}/rest/v1"
    for q in questions:
        payload={"paper_id":paper_id,"question_no":q["question_no"],"prompt":q["prompt"],
                 "explanation":q.get("explanation"),"correct_option_id":q.get("correct_option_id"),
                 "extraction_confidence":q.get("extraction_confidence"),
                 "answer_confidence":q.get("answer_confidence"),"needs_review":q.get("needs_review",True)}
        response=requests.post(f"{base}/questions?on_conflict=paper_id,question_no",
            headers={**headers,"Prefer":"resolution=merge-duplicates,return=representation"},json=payload,timeout=30)
        response.raise_for_status()
        records=response.json()
        if not records: raise RuntimeError(f"Could not persist question {q['question_no']}")
        question_id=records[0]["id"]
        requests.delete(f"{base}/question_options?question_id=eq.{question_id}",headers=headers,timeout=30).raise_for_status()
        options=[{"question_id":question_id,"id":o["id"],"option_label":o["label"],"option_text":o["text"]} for o in q["options"]]
        if options: requests.post(f"{base}/question_options",headers=headers,json=options,timeout=30).raise_for_status()
    requests.patch(f"{base}/question_papers?id=eq.{paper_id}",headers=headers,json={"status":"review"},timeout=30).raise_for_status()


class ProcessRequest(BaseModel):
    paper_id: str
    question_file_url: HttpUrl
    answer_key_file_url: HttpUrl

def download(url: str) -> bytes:
    r=requests.get(url, timeout=90)
    r.raise_for_status()
    if len(r.content)>50*1024*1024: raise ValueError("File exceeds 50 MB limit")
    return r.content

def extract_pdf(data: bytes) -> str:
    doc=fitz.open(stream=data,filetype="pdf")
    chunks=[]
    for page in doc:
        text=page.get_text("text").strip()
        if len(text)<40:
            pix=page.get_pixmap(matrix=fitz.Matrix(2,2),alpha=False)
            image=Image.open(io.BytesIO(pix.tobytes("png")))
            text=pytesseract.image_to_string(image,config="--psm 6")
        chunks.append(text)
    return "\n".join(chunks)

def extract_image(data: bytes) -> str:
    return pytesseract.image_to_string(Image.open(io.BytesIO(data)),config="--psm 6")

def get_text(url: str) -> str:
    data=download(url)
    if data[:4]==b"%PDF" or url.lower().split("?")[0].endswith(".pdf"):
        return extract_pdf(data)
    return extract_image(data)

def parse_questions(text: str):
    # Handles common formats: "1. Question ... A) ... B) ... C) ... D) ..."
    # Complex layouts must be corrected in the review UI or a future LLM parser.
    pattern=re.compile(r"(?ms)(?:^|\n)\s*(\d{1,3})[.)]\s*(.*?)(?=(?:\n\s*\d{1,3}[.)]\s)|\Z)")
    found=[]
    for match in pattern.finditer(text):
        number=int(match.group(1)); body=match.group(2).strip()
        opt_matches=list(re.finditer(r"(?m)(?:^|\n)\s*([A-D])[).]\s*",body))
        if len(opt_matches)<2: continue
        prompt=body[:opt_matches[0].start()].strip()
        options=[]
        for i,m in enumerate(opt_matches):
            end=opt_matches[i+1].start() if i+1<len(opt_matches) else len(body)
            value=body[m.end():end].strip()
            if value: options.append({"id":m.group(1),"label":m.group(1),"text":value})
        if prompt and len(options)>=2:
            found.append({"question_no":number,"prompt":prompt,"options":options,"explanation":None,"extraction_confidence":0.65})
    return found

def parse_key(text: str):
    # Supported examples: "1 - B", "1. B", "1) B"
    answers={}
    for m in re.finditer(r"(?m)^\s*(\d{1,3})\s*[-.):]\s*([A-D])\b",text.upper()):
        answers[int(m.group(1))]=m.group(2)
    return answers

@app.get("/health")
def health(): return {"status":"ok"}

@app.post("/process")
def process(payload: ProcessRequest):
    try:
        qtext=get_text(str(payload.question_file_url))
        atext=get_text(str(payload.answer_key_file_url))
        questions=parse_questions(qtext)
        key=parse_key(atext)
        for q in questions:
            answer=key.get(q["question_no"])
            q["correct_option_id"]=answer
            q["answer_confidence"]=0.9 if answer and any(o["id"]==answer for o in q["options"]) else 0.0
            q["needs_review"]=not(answer and any(o["id"]==answer for o in q["options"]))
        persist_questions(payload.paper_id, questions)
        return {"paper_id":payload.paper_id,"extracted_count":len(questions),"matched_count":sum(1 for q in questions if q["correct_option_id"]),"questions":questions,"status":"review"}
    except Exception as exc:
        raise HTTPException(status_code=422,detail=f"Document processing failed: {exc}")
