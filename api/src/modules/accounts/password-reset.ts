// Sending the "reset your password" code.

import type { Db } from '../../shared/db';
import { issueCode } from './codes';
import { sendMail } from './mail';
import { resetPasswordTemplate } from './mail-templates';

// Issues a code and emails it. Throws 429 (cooldown) or 502 (mail provider failed).
export async function sendResetCode(db: Db, user: { id: string; email: string }) {
  const code = await issueCode(db, user.id, 'reset_password');
  await sendMail({ to: user.email, ...resetPasswordTemplate(code) });
}
