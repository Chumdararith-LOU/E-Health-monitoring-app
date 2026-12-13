import urllib.parse

try:
    from botocore.exceptions import ClientError
except ImportError:  # pragma: no cover - local test fallback when botocore is absent
    class ClientError(Exception):
        pass

ALLOWED_EXTENSIONS = ('.jpg', '.jpeg', '.png')
MAX_BYTES = 5 * 1024 * 1024
INCOMING_PREFIX = 'incoming/'
ACCEPTED_PREFIX = 'photos/'
REJECTED_PREFIX = 'rejected/'

_s3_client = None


def _get_s3_client():
    global _s3_client
    if _s3_client is None:
        import boto3
        _s3_client = boto3.client('s3')
    return _s3_client


def validate_photo(filename, size):
    """Check extension and byte size for an uploaded device photo."""
    if not filename.lower().endswith(ALLOWED_EXTENSIONS):
        return False, 'invalid type'
    if size <= 0:
        return False, 'empty file'
    if size > MAX_BYTES:
        return False, 'too large'
    return True, 'ok'


def process_event(event, s3_client=None):
    """Validate objects uploaded to incoming/ and move them to photos/ or rejected/."""
    s3 = s3_client or _get_s3_client()
    results = []

    for record in event.get('Records', []):
        bucket = record['s3']['bucket']['name']
        key = urllib.parse.unquote_plus(record['s3']['object']['key'])

        if not key.startswith(INCOMING_PREFIX) or key.endswith('/'):
            print(f'skipped {key}')
            continue

        rel_path = key[len(INCOMING_PREFIX):]
        filename = rel_path.split('/')[-1]

        try:
            size = s3.head_object(Bucket=bucket, Key=key)['ContentLength']
        except ClientError:
            print(f'already handled {key}')
            continue

        ok, reason = validate_photo(filename, size)
        target = (ACCEPTED_PREFIX if ok else REJECTED_PREFIX) + rel_path

        s3.copy_object(
            Bucket=bucket,
            Key=target,
            CopySource={'Bucket': bucket, 'Key': key},
        )
        s3.delete_object(Bucket=bucket, Key=key)

        if ok:
            print(f'accepted {key} ({size} bytes) -> {target}')
        else:
            print(f'rejected {key} ({size} bytes, {reason}) -> {target}')

        results.append({
            'bucket': bucket,
            'source': key,
            'target': target,
            'size': size,
            'accepted': ok,
            'reason': reason,
        })

    return results


def lambda_handler(event, context):
    return {'results': process_event(event)}
