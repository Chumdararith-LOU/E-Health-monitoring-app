import type { Role } from './common';
import type { CustomFieldDto, EntryMethod } from './readings';

export type LinkRelation = 'doctor' | 'caretaker' | 'family';
export type LinkStatus = 'active' | 'pending' | 'revoked';

export type PhotoStatus = 'pending' | 'accepted' | 'rejected';

export interface SyncReadingPushItem {
  id: string;
  patientId: string;
  measuredAt: string;
  method: EntryMethod;
  note?: string | null;
  photoUri?: string | null;
  photoStatus?: PhotoStatus | null;
  values: Record<string, number>;
  createdAt?: string;
  updatedAt: string;
  deletedAt?: string | null;
}

export interface SyncReminderPushItem {
  patientId: string;
  enabled: boolean;
  minutesAfterMidnight: number;
  updatedAt: string;
}

export interface SyncPushRequest {
  readings: SyncReadingPushItem[];
  reminders?: SyncReminderPushItem[];
}

export interface SyncRejectedItem {
  id: string;
  code: string;
  messageKey: string;
}

export interface SyncPushResponse {
  serverTime: string;
  acceptedReadingIds: string[];
  rejectedReadings: SyncRejectedItem[];
  acceptedReminderPatientIds: string[];
  rejectedReminders: SyncRejectedItem[];
}

export interface SyncUserDto {
  id: string;
  role: Role;
  nameEn: string;
  nameKm: string;
  phone: string | null;
  age: number | null;
  conditionsEn: string | null;
  conditionsKm: string | null;
  updatedAt: string;
}

export interface SyncPatientLinkDto {
  id: string;
  patientId: string;
  userId: string;
  permission: 'read' | 'write';
  relation: LinkRelation; // stand-in derived from permission until the apps read it
  status: LinkStatus;
  initiatedByPatient: boolean;
  createdAt: string;
  updatedAt: string;
}

export interface SyncDoctorNoteDto {
  id: string;
  patientId: string;
  authorId: string;
  text: string;
  createdAt: string;
  deletedAt: string | null;
}

export interface SyncReminderDto {
  patientId: string;
  enabled: boolean;
  minutesAfterMidnight: number;
  updatedAt: string;
}

export interface SyncReadingDto {
  id: string;
  patientId: string;
  enteredBy: string;
  measuredAt: string;
  method: EntryMethod;
  note: string | null;
  photoUri: string | null;
  photoStatus: PhotoStatus | null;
  values: Record<string, number>;
  createdAt: string;
  updatedAt: string;
  deletedAt: string | null;
}

export interface SyncPullResponse {
  serverTime: string;
  revokedPatientIds: string[];
  users: SyncUserDto[];
  links: SyncPatientLinkDto[];
  customFields: CustomFieldDto[];
  readings: SyncReadingDto[];
  doctorNotes: SyncDoctorNoteDto[];
  reminders: SyncReminderDto[];
}
