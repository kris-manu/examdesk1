# Ingestion service

This service currently extracts selectable PDF text with PyMuPDF and uses Tesseract OCR for scanned pages/images. It parses common numbered MCQ patterns and answer keys. It returns structured JSON for review. It does not directly write to Supabase: keep database writes behind a trusted server-side service using a Supabase service-role key, never the browser.

For a production deployment, add a server-side worker that consumes `/process` results, persists questions/options, records extraction logs and updates the paper status to `review`. Add API authentication, signed URL validation, rate limits and strict MIME/page limits.

Install Tesseract: Ubuntu: `sudo apt install tesseract-ocr`.
