import type { AuthUser } from '@ehealth/types';
import type { RequestHandler } from 'express';
import { forbidden, unauthorized } from './errors';

export type AccessChecker = (user: AuthUser, patientId: string) => Promise<boolean>;

let checker: AccessChecker | undefined;

// Called by the accounts module from its startup hook to plug in the real rule.
export function registerAccessChecker(fn: AccessChecker): void {
  checker = fn;
}

export async function canView(user: AuthUser, patientId: string): Promise<boolean> {
  if (checker) return checker(user, patientId);
  // Without the accounts module only the owner and admins get in.
  return user.role === 'admin' || user.id === patientId;
}

// Use after requireAuth.
export const requirePatientAccess =
  (paramName = 'patientId'): RequestHandler =>
  async (req, _res, next) => {
    if (!req.user) return next(unauthorized());
    const patientId = req.params[paramName];
    next(
      typeof patientId === 'string' && (await canView(req.user, patientId))
        ? undefined
        : forbidden(),
    );
  };
