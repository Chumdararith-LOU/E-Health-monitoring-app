ALTER TABLE "patient_links" ADD COLUMN "permission" text DEFAULT 'read' NOT NULL;--> statement-breakpoint
-- Existing data: caretakers could log readings, so their links become 'write'.
UPDATE "patient_links" SET "permission" = 'write' WHERE "relation" = 'caretaker';--> statement-breakpoint
-- Patient, caretaker, family and doctor are now one role.
UPDATE "users" SET "role" = 'user' WHERE "role" <> 'admin';
