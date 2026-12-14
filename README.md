# MCQ Practice Platform

React + TypeScript + Tailwind + Supabase frontend, plus a Python FastAPI document-ingestion service.

## Included
- Admin/student role-aware app shell
- Admin paper creation and PDF/image upload to Supabase Storage
- Ingestion API integration (selectable-text PDFs + scanned PDFs/images)
- Review queue for extracted questions and answer-key matches
- Question-paper-wise student library
- Practice mode with immediate explanations
- Exam mode with timer, deferred feedback and result summary
- Supabase SQL schema, RLS policies and storage bucket setup

## 1. Supabase setup
1. Create a Supabase project.
2. Run `supabase/schema.sql` in the SQL editor.
3. Create a private Storage bucket named `exam-files` (or run the SQL bucket statement if supported).
4. Copy `.env.example` to `.env` and set the project URL and anon key.
5. Create your first user using Supabase Auth. Promote that user to admin by running:
   ```sql
   update public.profiles set role = 'admin' where id = '<AUTH_USER_UUID>';
   ```
   A profile row is created by the signup trigger.

## 2. Frontend
```bash
npm install
npm run dev
```

## 3. OCR service
Requires Python 3.11+, Tesseract OCR installed on the host, and optionally Poppler for PDF rendering.
```bash
cd ingestion
python -m venv .venv
source .venv/bin/activate
pip install -r requirements.txt
uvicorn app:app --reload --port 8000
```
Set `VITE_INGESTION_API_URL=http://localhost:8000`. Set `SUPABASE_URL` and `SUPABASE_SERVICE_ROLE_KEY` in the ingestion service environment. The service-role key must stay on the server and must never be added to the Vite `.env` file.

The service extracts text from selectable PDFs with PyMuPDF. Pages with little text are rendered and OCR'd with Tesseract. The first implementation uses conservative text-pattern parsing, persists extracted questions/options through the Supabase REST API, and moves the paper into the review queue. Complex layouts, columns, handwritten keys and ambiguous OCR must be verified by an admin. It intentionally does not auto-publish.

## 4. Important production work
- Configure Supabase Auth email confirmation and redirect URLs.
- Keep service-role keys only on trusted server-side infrastructure; never expose them in Vite.
- Protect the ingestion service with authentication/rate limiting before public deployment.
- Add malware scanning, file size/page limits, audit logs and backups.
- Use a structured LLM parser behind the ingestion API for difficult paper formats; keep human review mandatory.
- Configure exam policies (duration, marks, negative marks) per paper.
