import { FORM_TITLES } from '@gen-ui/shared';
import { DialogDescription, DialogHeader, DialogTitle } from '@/components/ui/dialog';
import { PasswordForm } from '@/features/profile/components/password-form';
import type { FormProps } from '../../types';

/** The Profile page's password form, always blank: the passwords are typed here, never into the chat. */
export function ChangePasswordBody({ disabled, onSaved }: FormProps<'changePassword'>) {
  return (
    <>
      <DialogHeader>
        <DialogTitle>{FORM_TITLES.changePassword}</DialogTitle>
        <DialogDescription>Changing your password signs you out everywhere else. This tab stays signed in.</DialogDescription>
      </DialogHeader>
      <PasswordForm disabled={disabled} onSaved={(user) => onSaved(user.id)} />
    </>
  );
}
