// Where doctor documents are kept. Two stores with the same three calls:
//   local  a private folder (development; nothing serves it)
//   s3     a private bucket, encrypted at rest (production)
// The database keeps only the key. Choose with STORAGE_DRIVER.

import { mkdir, readFile, rm, writeFile } from 'node:fs/promises';
import { join } from 'node:path';
import {
  DeleteObjectCommand,
  GetObjectCommand,
  PutObjectCommand,
  S3Client,
} from '@aws-sdk/client-s3';
import { config } from '../../config';

export interface DocumentStore {
  put(key: string, bytes: Buffer, mime: string): Promise<void>;
  get(key: string): Promise<Buffer | null>;
  delete(key: string): Promise<void>;
}

// Keys are made by us (a UUID), but never let one reach outside the folder or prefix.
function safeKey(key: string): string {
  if (!/^[A-Za-z0-9_-]{1,100}$/.test(key)) throw new Error('bad document key');
  return key;
}

export function createLocalStore(dir: string): DocumentStore {
  return {
    async put(key, bytes) {
      await mkdir(dir, { recursive: true });
      await writeFile(join(dir, safeKey(key)), bytes);
    },
    async get(key) {
      try {
        return await readFile(join(dir, safeKey(key)));
      } catch (error) {
        if ((error as NodeJS.ErrnoException).code === 'ENOENT') return null;
        throw error;
      }
    },
    async delete(key) {
      await rm(join(dir, safeKey(key)), { force: true });
    },
  };
}

const S3_PREFIX = 'doctor-documents/';

export function createS3Store(client: Pick<S3Client, 'send'>, bucket: string): DocumentStore {
  const location = (key: string) => ({ Bucket: bucket, Key: S3_PREFIX + safeKey(key) });
  return {
    async put(key, bytes, mime) {
      await client.send(
        new PutObjectCommand({
          ...location(key),
          Body: bytes,
          ContentType: mime,
          ServerSideEncryption: 'AES256',
        }),
      );
    },
    async get(key) {
      try {
        const res = await client.send(new GetObjectCommand(location(key)));
        return Buffer.from((await res.Body?.transformToByteArray()) ?? []);
      } catch (error) {
        if ((error as { name?: string }).name === 'NoSuchKey') return null;
        throw error;
      }
    },
    async delete(key) {
      await client.send(new DeleteObjectCommand(location(key)));
    },
  };
}

let store: DocumentStore | undefined;

export function getDocumentStore(): DocumentStore {
  store ??=
    config.STORAGE_DRIVER === 's3'
      ? createS3Store(
          new S3Client({
            region: config.AWS_REGION,
            endpoint: config.S3_ENDPOINT,
            forcePathStyle: Boolean(config.S3_ENDPOINT), // MinIO and LocalStack need this
          }),
          config.S3_BUCKET!,
        )
      : createLocalStore(config.STORAGE_DIR);
  return store;
}

// For tests.
export function setDocumentStore(next: DocumentStore | undefined): void {
  store = next;
}
