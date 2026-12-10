import { useId, useState, type ChangeEvent, type FormEvent } from 'react';
import { ChangePasswordSchema, PASSWORD_MIN_LENGTH, type PublicUser } from '@gen-ui/shared';
import { Field } from '@/components/form/field';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { getErrorMessage } from '@/lib/api/errors';
import { fieldErrors } from '@/lib/form';
import { useChangePassword } from '../api/mutations';

const emptyForm = { currentPassword: '', newPassword: '', confirmPassword: '' };
type PasswordField = keyof typeof emptyForm;

/**
 * The change password form: the three fields and the button, with no heading
 * of its own. The Profile page shows it in a card under the card's title; the
 * assistant shows it inside an answer (`InlineDialog`) under a dialog title.
 * The passwords are typed here only, never into the chat.
 */
export function PasswordForm({
  disabled = false,
  onSaved,
}: {
  /** Keeps the button off, e.g. while the answer that opened the form is still streaming. */
  disabled?: boolean;
  onSaved?: (user: PublicUser) => void;
}) {
  const id = useId();
  const [form, setForm] = useState(emptyForm);
  const [errors, setErrors] = useState<Record<string, string>>({});
  const changePassword = useChangePassword();

  const set = (field: PasswordField) => (event: ChangeEvent<HTMLInputElement>) =>
    setForm((previous) => ({ ...previous, [field]: event.target.value }));

  const onSubmit = (event: FormEvent) => {
    event.preventDefault();

    if (form.newPassword !== form.confirmPassword) {
      setErrors({ confirmPassword: 'Passwords do not match' });
      return;
    }

    const parsed = ChangePasswordSchema.safeParse({
      currentPassword: form.currentPassword,
      newPassword: form.newPassword,
    });
    if (!parsed.success) {
      setErrors(fieldErrors(parsed.error));
      return;
    }

    setErrors({});
    changePassword.mutate(parsed.data, {
      onSuccess: (session) => {
        setForm(emptyForm);
        changePassword.reset();
        onSaved?.(session.user);
      },
    });
  };

  return (
    <form onSubmit={onSubmit} className="space-y-4" noValidate>
      <Field id={`${id}-current`} label="Current password" error={errors.currentPassword}>
        <Input
          id={`${id}-current`}
          type="password"
          value={form.currentPassword}
          onChange={set('currentPassword')}
          autoComplete="current-password"
        />
      </Field>
      <Field
        id={`${id}-new`}
        label="New password"
        hint={`At least ${PASSWORD_MIN_LENGTH} characters.`}
        error={errors.newPassword}
      >
        <Input
          id={`${id}-new`}
          type="password"
          value={form.newPassword}
          onChange={set('newPassword')}
          autoComplete="new-password"
        />
      </Field>
      <Field id={`${id}-confirm`} label="Confirm new password" error={errors.confirmPassword}>
        <Input
          id={`${id}-confirm`}
          type="password"
          value={form.confirmPassword}
          onChange={set('confirmPassword')}
          autoComplete="new-password"
        />
      </Field>
      {changePassword.isError && (
        <p className="text-sm text-destructive" role="alert">
          {getErrorMessage(changePassword.error)}
        </p>
      )}
      <div className="flex justify-end">
        <Button type="submit" disabled={disabled || changePassword.isPending}>
          {changePassword.isPending ? 'Updating…' : 'Change password'}
        </Button>
      </div>
    </form>
  );
}
