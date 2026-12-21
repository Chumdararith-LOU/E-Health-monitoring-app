import { mkdtemp, readdir, rm } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { DeleteObjectCommand, GetObjectCommand, PutObjectCommand } from '@aws-sdk/client-s3';
import { afterAll, describe, expect, it } from 'vitest';
import { createLocalStore, createS3Store } from './documents';

const dirs: string[] = [];
const tempDir = async () => {
  const dir = await mkdtemp(join(tmpdir(), 'ehealth-docs-'));
  dirs.push(dir);
  return dir;
};

afterAll(async () => {
  for (const dir of dirs) await rm(dir, { recursive: true, force: true });
});

describe('local document store', () => {
  it('saves, reads and deletes a file, and says null for a missing one', async () => {
    const dir = await tempDir();
    const store = createLocalStore(join(dir, 'nested'));
    await store.put('abc-123', Buffer.from('hello'), 'application/pdf');
    expect((await store.get('abc-123'))?.toString()).toBe('hello');
    await store.delete('abc-123');
    expect(await store.get('abc-123')).toBeNull();
    await store.delete('abc-123'); // deleting twice is fine
  });

  it('refuses a key that could reach outside the folder', async () => {
    const dir = await tempDir();
    const store = createLocalStore(dir);
    for (const key of ['../escape', 'a/b', '..', '', 'x'.repeat(101)]) {
      await expect(store.put(key, Buffer.from('x'), 'image/png')).rejects.toThrow(
        'bad document key',
      );
    }
    expect(await readdir(dir)).toEqual([]);
  });
});

describe('S3 document store', () => {
  // a stand-in client: remembers what it was asked to do
  function fakeClient() {
    const sent: unknown[] = [];
    const objects = new Map<string, Buffer>();
    return {
      sent,
      client: {
        send: async (command: unknown) => {
          sent.push(command);
          if (command instanceof PutObjectCommand) {
            objects.set(command.input.Key!, command.input.Body as Buffer);
            return {};
          }
          if (command instanceof GetObjectCommand) {
            const body = objects.get(command.input.Key!);
            if (!body) throw Object.assign(new Error('missing'), { name: 'NoSuchKey' });
            return { Body: { transformToByteArray: async () => new Uint8Array(body) } };
          }
          if (command instanceof DeleteObjectCommand) {
            objects.delete(command.input.Key!);
            return {};
          }
          throw new Error('unexpected command');
        },
      },
    };
  }

  it('writes encrypted objects under one prefix of the bucket', async () => {
    const { client, sent } = fakeClient();
    const store = createS3Store(client as never, 'my-private-bucket');
    await store.put('app-1', Buffer.from('licence'), 'image/jpeg');
    expect((sent[0] as PutObjectCommand).input).toMatchObject({
      Bucket: 'my-private-bucket',
      Key: 'doctor-documents/app-1',
      ContentType: 'image/jpeg',
      ServerSideEncryption: 'AES256',
    });
  });

  it('reads back what it wrote, deletes it, and says null once it is gone', async () => {
    const { client } = fakeClient();
    const store = createS3Store(client as never, 'b');
    await store.put('app-2', Buffer.from('licence'), 'application/pdf');
    expect((await store.get('app-2'))?.toString()).toBe('licence');
    await store.delete('app-2');
    expect(await store.get('app-2')).toBeNull();
  });

  it('refuses a key that would leave the prefix', async () => {
    const { client } = fakeClient();
    await expect(
      createS3Store(client as never, 'b').put('../x', Buffer.from('x'), 'image/png'),
    ).rejects.toThrow('bad document key');
  });
});
