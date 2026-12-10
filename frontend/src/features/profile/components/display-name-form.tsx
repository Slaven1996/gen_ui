import { useId, useState, type FormEvent } from 'react';
import { UpdateProfileSchema, type PublicUser } from '@gen-ui/shared';
import { Field } from '@/components/form/field';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { getErrorMessage } from '@/lib/api/errors';
import { useUpdateProfile } from '../api/mutations';

/**
 * The display name form: the name, the read-only email and the buttons, with
 * no heading of its own. The Profile page shows it in a card under the card's
 * title; the assistant shows it inside an answer (`InlineDialog`) under a
 * dialog title, with `prefill` (the new name the user asked for) over the
 * current name, hinting what it was.
 */
export function DisplayNameForm({
  currentName,
  email,
  prefill,
  disabled = false,
  onSaved,
}: {
  currentName: string;
  email: string;
  /** A new name to start from instead of the current one. */
  prefill?: string;
  /** Keeps the button off, e.g. while the answer that opened the form is still streaming. */
  disabled?: boolean;
  onSaved?: (user: PublicUser) => void;
}) {
  const id = useId();
  const [name, setName] = useState(prefill ?? currentName);
  const [error, setError] = useState<string>();
  const updateProfile = useUpdateProfile();

  const dirty = name.trim() !== currentName;
  // A name the assistant filled in says what it was.
  const was = prefill !== undefined && prefill !== currentName ? `Was ${currentName}` : undefined;

  const onSubmit = (event: FormEvent) => {
    event.preventDefault();
    const parsed = UpdateProfileSchema.safeParse({ name });
    if (!parsed.success) {
      setError(parsed.error.issues[0]?.message);
      return;
    }
    setError(undefined);
    updateProfile.mutate(parsed.data, {
      onSuccess: (updated) => {
        setName(updated.name);
        onSaved?.(updated);
      },
    });
  };

  const reset = () => {
    setName(currentName);
    setError(undefined);
  };

  return (
    <form onSubmit={onSubmit} className="space-y-4" noValidate>
      <Field id={`${id}-name`} label="Name" hint={was} error={error}>
        <Input
          id={`${id}-name`}
          value={name}
          onChange={(event) => setName(event.target.value)}
          autoComplete="name"
        />
      </Field>
      <Field
        id={`${id}-email`}
        label="Email"
        hint="Your email is your sign-in identifier and cannot be changed here."
      >
        <Input id={`${id}-email`} value={email} disabled readOnly autoComplete="email" />
      </Field>
      {updateProfile.isError && (
        <p className="text-sm text-destructive" role="alert">
          {getErrorMessage(updateProfile.error)}
        </p>
      )}
      <div className="flex justify-end gap-2">
        {dirty && (
          <Button type="button" variant="ghost" onClick={reset}>
            Cancel
          </Button>
        )}
        <Button type="submit" disabled={disabled || !dirty || updateProfile.isPending}>
          {updateProfile.isPending ? 'Saving…' : 'Save changes'}
        </Button>
      </div>
    </form>
  );
}
