// 열람 암호는 없고 편집·복사 제한만 걸린 PDF(교육청 배포본에 있다)는 뷰어에서는 그냥 열리지만
// 내용이 암호화돼 있어 pdf-lib 로 쪽을 잘라 낼 수 없다. 원본은 그대로 두고, 추출에 쓸 사본만
// poppler(pdftocairo)로 풀어 쓴다. 열람 암호가 있거나 도구가 없으면 원본을 그대로 돌려준다.
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { execFile as execFileCb } from 'node:child_process';
import { promisify } from 'node:util';
import { randomUUID } from 'node:crypto';

const execFile = promisify(execFileCb);

export function isEncryptedPdf(buffer) {
  if (!buffer || !buffer.length) return false;
  return Buffer.from(buffer).includes('/Encrypt');
}

export async function unlockPdfBuffer(buffer, { log = null } = {}) {
  if (!isEncryptedPdf(buffer)) return buffer;
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'pb-pdf-unlock-'));
  const src = path.join(dir, `${randomUUID()}.pdf`);
  const out = path.join(dir, `${randomUUID()}.pdf`);
  try {
    fs.writeFileSync(src, buffer);
    await execFile('pdftocairo', ['-pdf', src, out], {
      timeout: 120_000,
      windowsHide: true,
    });
    const unlocked = fs.readFileSync(out);
    if (!unlocked.length || isEncryptedPdf(unlocked)) return buffer;
    if (typeof log === 'function') {
      log('pdf_unlocked', { originalBytes: buffer.length, unlockedBytes: unlocked.length });
    }
    return unlocked;
  } catch (err) {
    if (typeof log === 'function') {
      log('pdf_unlock_failed', { message: String(err?.message || err).slice(0, 200) });
    }
    return buffer;
  } finally {
    try {
      fs.rmSync(dir, { recursive: true, force: true });
    } catch (_) {
      // 임시 폴더 정리는 실패해도 추출을 막지 않는다.
    }
  }
}
