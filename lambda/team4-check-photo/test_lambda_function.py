import io
import unittest
from contextlib import redirect_stdout

from lambda_function import ClientError, MAX_BYTES, process_event


class FakeS3:
    def __init__(self, objects=None):
        self.objects = dict(objects or {})

    def head_object(self, Bucket, Key):
        if (Bucket, Key) not in self.objects:
            raise ClientError('NotFound')
        return {'ContentLength': self.objects[(Bucket, Key)]}

    def copy_object(self, Bucket, Key, CopySource):
        src = (CopySource['Bucket'], CopySource['Key'])
        if src not in self.objects:
            raise ClientError('NoSuchKey')
        self.objects[(Bucket, Key)] = self.objects[src]

    def delete_object(self, Bucket, Key):
        self.objects.pop((Bucket, Key), None)


def s3_event(bucket, key):
    return {
        'Records': [
            {
                'eventName': 'ObjectCreated:Put',
                's3': {
                    'bucket': {'name': bucket},
                    'object': {'key': key},
                },
            }
        ]
    }


class CheckPhotoTests(unittest.TestCase):
    BUCKET = 'team4-photos-123456789012'

    def test_accepts_valid_jpg_and_decodes_spaces(self):
        s3 = FakeS3({(self.BUCKET, 'incoming/my bp photo.PNG'): 52310})
        buf = io.StringIO()
        with redirect_stdout(buf):
            res = process_event(s3_event(self.BUCKET, 'incoming/my+bp+photo.PNG'), s3_client=s3)

        self.assertEqual(len(res), 1)
        self.assertTrue(res[0]['accepted'])
        self.assertEqual(res[0]['target'], 'photos/my bp photo.PNG')
        self.assertIn((self.BUCKET, 'photos/my bp photo.PNG'), s3.objects)
        self.assertNotIn((self.BUCKET, 'incoming/my bp photo.PNG'), s3.objects)
        self.assertIn('accepted incoming/my bp photo.PNG (52310 bytes) -> photos/my bp photo.PNG', buf.getvalue())

    def test_rejects_invalid_extension(self):
        s3 = FakeS3({(self.BUCKET, 'incoming/notes.pdf'): 12000})
        buf = io.StringIO()
        with redirect_stdout(buf):
            res = process_event(s3_event(self.BUCKET, 'incoming/notes.pdf'), s3_client=s3)

        self.assertEqual(len(res), 1)
        self.assertFalse(res[0]['accepted'])
        self.assertEqual(res[0]['reason'], 'invalid type')
        self.assertIn((self.BUCKET, 'rejected/notes.pdf'), s3.objects)
        self.assertNotIn((self.BUCKET, 'incoming/notes.pdf'), s3.objects)
        self.assertIn('rejected incoming/notes.pdf (12000 bytes, invalid type) -> rejected/notes.pdf', buf.getvalue())

    def test_rejects_oversized_photo(self):
        s3 = FakeS3({(self.BUCKET, 'incoming/huge.jpg'): MAX_BYTES + 1})
        res = process_event(s3_event(self.BUCKET, 'incoming/huge.jpg'), s3_client=s3)

        self.assertFalse(res[0]['accepted'])
        self.assertEqual(res[0]['reason'], 'too large')
        self.assertIn((self.BUCKET, 'rejected/huge.jpg'), s3.objects)
        self.assertNotIn((self.BUCKET, 'incoming/huge.jpg'), s3.objects)

    def test_rejects_empty_file(self):
        s3 = FakeS3({(self.BUCKET, 'incoming/empty.jpg'): 0})
        res = process_event(s3_event(self.BUCKET, 'incoming/empty.jpg'), s3_client=s3)

        self.assertFalse(res[0]['accepted'])
        self.assertEqual(res[0]['reason'], 'empty file')
        self.assertIn((self.BUCKET, 'rejected/empty.jpg'), s3.objects)

    def test_skips_duplicate_event_safely(self):
        s3 = FakeS3({})
        buf = io.StringIO()
        with redirect_stdout(buf):
            res = process_event(s3_event(self.BUCKET, 'incoming/already.jpg'), s3_client=s3)

        self.assertEqual(res, [])
        self.assertIn('already handled incoming/already.jpg', buf.getvalue())

    def test_ignores_keys_outside_incoming_and_folder_markers(self):
        s3 = FakeS3({
            (self.BUCKET, 'photos/bp-01.jpg'): 4000,
            (self.BUCKET, 'incoming/'): 0,
        })
        res1 = process_event(s3_event(self.BUCKET, 'photos/bp-01.jpg'), s3_client=s3)
        res2 = process_event(s3_event(self.BUCKET, 'incoming/'), s3_client=s3)

        self.assertEqual(res1, [])
        self.assertEqual(res2, [])
        self.assertIn((self.BUCKET, 'photos/bp-01.jpg'), s3.objects)


if __name__ == '__main__':
    unittest.main()
