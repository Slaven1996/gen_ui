import { FORM_TITLES } from '@gen-ui/shared';
import { DialogDescription, DialogHeader, DialogTitle } from '@/components/ui/dialog';
import { DisplayNameForm } from '@/features/profile/components/display-name-form';
import { useAuth } from '@/lib/auth/auth-store';
import type { FormProps } from '../../types';

/** The Profile page's display name form, on the signed-in user's own name, with Claude's new name over it. */
export function EditDisplayNameBody({ input, disabled, onSaved }: FormProps<'editDisplayName'>) {
  const { user } = useAuth();
  if (!user) return null;
  return (
    <>
      <DialogHeader>
        <DialogTitle>{FORM_TITLES.editDisplayName}</DialogTitle>
        <DialogDescription>Shown in the sidebar, and to the assistant.</DialogDescription>
      </DialogHeader>
      <DisplayNameForm
        currentName={user.name}
        email={user.email}
        prefill={input.name}
        disabled={disabled}
        onSaved={(saved) => onSaved(saved.id)}
      />
    </>
  );
}
