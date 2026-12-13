'use strict';

const copy = document.getElementById('copy-invitation');
const feedback = document.getElementById('copy-feedback');
const manual = document.getElementById('copy-manually');

function invitation() {
  const current = new URL(window.location.href);
  const token = current.hash.slice(1);
  if (current.protocol !== 'https:' || current.pathname !== '/invite/' ||
      current.search || !/^[A-Za-z0-9_-]{43}$/.test(token)) {
    return null;
  }
  return `${current.origin}/invite/#${token}`;
}

copy.hidden = invitation() === null;
copy.addEventListener('click', async () => {
  const link = invitation();
  if (!link) return;
  try {
    await navigator.clipboard.writeText(link);
    manual.hidden = true;
    manual.value = '';
    feedback.textContent = '초대 링크를 복사했어요.';
  } catch (_) {
    feedback.textContent = '아래 주소를 직접 복사해주세요.';
    manual.value = link;
    manual.hidden = false;
    manual.focus();
    manual.select();
  }
});

window.addEventListener('pagehide', () => {
  manual.value = '';
  manual.hidden = true;
  feedback.textContent = '';
});
