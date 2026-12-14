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

### Student progress dashboard migration
If you already created the database before adding student profiles, run this migration once in the Supabase SQL editor. It allows a learning session over the complete question bank to be saved without a single paper ID and stores a display title for the history.

```sql
alter table public.student_attempts alter column paper_id drop not null;
alter table public.student_attempts add column if not exists paper_title text;
```

Each signed-in student can open **My profile** from the top bar. The dashboard reads only that student's own `student_attempts` records and summarizes learning mode and mock tests separately (attempted, correct, wrong, unanswered, score and session history).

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

## Student experience updates

- **Light / dark theme:** the theme toggle is available in the workspace, question session and results views. The preference is saved in browser local storage.
- **Learning mode:** answers are checked immediately. The selected answer is locked for that question, and the student sees correct/incorrect feedback plus the explanation before moving on.
- **Model exam:** students complete the paper without answer hints. The exam timer runs for the configured duration, and answers are evaluated when the paper is submitted or time expires.
- **Detailed results:** the summary includes score, correct, wrong, unanswered, accuracy, attempted count and total marks. The review lists the student's answer, correct answer and explanation for every question.

## Student navigation and separate admin access

The student-facing workspace has exactly four primary sections:

1. **Question papers** — browse published papers; each paper offers Learning mode and Mock test.
2. **Question bank** — browse the combined set of questions extracted from all published papers and start a mixed learning session.
3. **Learning mode** — practise a selected paper or the complete question bank with immediate feedback and explanations.
4. **Mock test** — select a complete paper and attempt it under timed exam conditions; results are shown at the end.

The administrator interface is separate at `/admin`. Sign in there using a Supabase Auth account whose `profiles.role` is `admin`. Student navigation does not include upload or review controls. Create/promote the administrator account using the SQL command in the Supabase setup section above.

For local development, Vite's SPA fallback supports `/admin`. For deployment, configure the hosting provider to rewrite application routes to `index.html` so direct visits to `/admin` load the app.
