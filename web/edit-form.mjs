import { exclusive } from './storage.mjs';

// Each opening gets a fresh identity, including consecutive "new" forms
// whose original records are both null. A stale save owns neither the write
// nor any subsequent updates to the form.
export function bindEditForm(form, save, saved, failed) {
  const dialog = form.closest('dialog');
  const submit = form.querySelector('.primary');
  let active = null;
  function cancel() { active = null; }
  dialog.addEventListener('close', () => { if (!dialog.open) cancel(); });
  form.onsubmit = async event => {
    event.preventDefault();
    const edit = active;
    const current = () => edit === active && dialog.open && !form.hidden;
    if (!edit || !current() || submit.disabled) return;
    const data = Object.fromEntries(new FormData(form));
    submit.disabled = true;
    try {
      await exclusive(() => {
        if (current()) save(localStorage, data, edit.original);
      });
      if (current()) saved();
    } catch (error) {
      if (current()) failed(error);
    } finally {
      if (current()) submit.disabled = false;
    }
  };
  return {
    begin(original) {
      active = { original };
      submit.disabled = false;
    },
    cancel,
  };
}
