// Owner: Phayuk. Shared types for accounts: sign-in, register and the signed-in user.

import type { Role } from './common';

export interface UserDto {
  id: string;
  role: Role;
  nameEn: string;
  nameKm: string;
  email: string | null;
  phone: string | null;
  emailVerified: boolean;
}

export interface RegisterInput {
  nameEn?: string; // at least one of nameEn / nameKm is required
  nameKm?: string;
  email: string;
  phone?: string;
  password: string;
}

export interface LoginInput {
  identifier: string; // email or phone number
  password: string;
}

export interface AuthResponse {
  token: string;
  user: UserDto;
}

export interface VerifyEmailInput {
  code: string; // 6 digits from the email
}

export interface ForgotPasswordInput {
  email: string;
}

export interface ResetPasswordInput {
  email: string;
  code: string; // 6 digits from the email
  newPassword: string;
}

export interface ChangePasswordInput {
  currentPassword: string;
  newPassword: string;
}

export type MeResponse = UserDto;

// ---- admin ----

export interface AdminUserDto extends UserDto {
  suspendedAt: string | null;
  createdAt: string;
}

export interface SuspendUserInput {
  suspended?: boolean;
  role?: 'user'; // takes doctor status away
}

export interface AdminLinkDto {
  id: string;
  permission: 'read' | 'write';
  status: 'active' | 'pending' | 'revoked';
  createdAt: string;
  person: {
    id: string;
    nameEn: string;
    nameKm: string;
    email: string | null;
    phone: string | null;
  };
}

export interface AdminUserLinksDto {
  sharesWith: AdminLinkDto[]; // people who can see this user's data
  hasAccessTo: AdminLinkDto[]; // people whose data this user can see
}

// ---- sharing ----

export interface SharingCodeDto {
  code: string; // 6 digits (also what the QR contains), or a 32-character link token
  expiresAt: string;
}

export interface CreateSharingCodeInput {
  kind?: 'code' | 'link'; // default 'code'
}

export interface RedeemSharingCodeInput {
  code: string;
}

export interface SharingLinkDto {
  id: string;
  permission: 'read' | 'write';
  status: 'pending' | 'active';
  createdAt: string;
  person: {
    id: string;
    nameEn: string;
    nameKm: string;
    email: string | null;
    phone: string | null;
  };
}

export interface SharingListDto {
  sharedByMe: SharingLinkDto[]; // people who see, or are asking to see, my data
  sharedWithMe: SharingLinkDto[]; // people whose data I see, or have asked to see
}

export interface SharingPermissionInput {
  permission: 'read' | 'write';
}

// ---- doctor applications ----

export interface DoctorApplicationDto {
  id: string;
  status: 'pending' | 'approved' | 'rejected';
  licenseNo: string;
  createdAt: string;
  reviewedAt: string | null;
  rejectReason: string | null;
}

export interface AdminDoctorApplicationDto extends DoctorApplicationDto {
  documentMime: 'image/jpeg' | 'image/png' | 'application/pdf' | string;
  documentSize: number;
  applicant: {
    id: string;
    nameEn: string;
    nameKm: string;
    email: string | null;
    phone: string | null;
  };
}

export interface RejectApplicationInput {
  reason: string;
}

// ---- overview: me and the people who share their data with me ----

export interface OverviewPersonDto {
  person: {
    id: string;
    nameEn: string;
    nameKm: string;
    age: number | null;
    conditionsEn: string | null;
    conditionsKm: string | null;
  };
  isMe: boolean;
  /** self, or what the person allows me: read to view, write to also add readings */
  permission: 'self' | 'read' | 'write';
  latest: { measuredAt: string; values: Record<string, number> } | null;
  recordedToday: boolean;
  /** 7-day average per field; empty when there are no readings that week */
  avg7: Record<string, number>;
  outOfRange7: number;
  /** days without a reading in the last 7, from their first reading, not counting today */
  missedDays7: number;
  needsAttention: boolean;
}

export interface OverviewDto {
  /** attention first, then the newest data, people with no data last */
  people: OverviewPersonDto[];
}
