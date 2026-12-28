-- The `user` and `notes` tables of the notes service whose SQL also runs on Bun SQLite,
-- Cloudflare D1, and Rust/SQLx, as Drizzle wrote them. Not STRICT: `id text PRIMARY KEY` without
-- NOT NULL admits NULL, and each column admits every storage class.
CREATE TABLE `notes` (
	`id` text PRIMARY KEY,
	`owner_id` text NOT NULL,
	`title` text NOT NULL,
	`body` text NOT NULL,
	`created_at` integer NOT NULL,
	`updated_at` integer NOT NULL,
	CONSTRAINT `fk_notes_owner_id_user_id_fk` FOREIGN KEY (`owner_id`) REFERENCES `user`(`id`) ON DELETE CASCADE
);
--> statement-breakpoint
CREATE TABLE `user` (
	`id` text PRIMARY KEY,
	`name` text NOT NULL,
	`email` text NOT NULL UNIQUE,
	`email_verified` integer DEFAULT false NOT NULL,
	`image` text,
	`created_at` integer NOT NULL,
	`updated_at` integer NOT NULL
);
--> statement-breakpoint
CREATE INDEX `notes_owner_id_idx` ON `notes` (`owner_id`,`id`);
