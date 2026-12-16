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
  suspended: boolean;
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
