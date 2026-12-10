import { createFileRoute } from '@tanstack/react-router';
import { PageContainer } from '@/components/layout/page-container';
import { PageHeader } from '@/components/layout/page-header';
import { Avatar, AvatarFallback } from '@/components/ui/avatar';
import { Badge } from '@/components/ui/badge';
import {
  Card,
  CardContent,
  CardDescription,
  CardHeader,
  CardTitle,
} from '@/components/ui/card';
import { Separator } from '@/components/ui/separator';
import { DisplayNameForm } from '@/features/profile/components/display-name-form';
import { PasswordForm } from '@/features/profile/components/password-form';
import { useAuth } from '@/lib/auth/auth-store';

export const Route = createFileRoute('/_authenticated/profile')({
  staticData: { title: 'Profile' },
  component: ProfilePage,
});

const initialsOf = (name: string) =>
  name
    .split(/\s+/)
    .filter(Boolean)
    .slice(0, 2)
    .map((part) => part[0]?.toUpperCase())
    .join('');

const formatDate = (value: string | null) =>
  value
    ? new Date(value).toLocaleString(undefined, { dateStyle: 'medium', timeStyle: 'short' })
    : '—';

function ProfilePage() {
  const { user } = useAuth();

  if (!user) return null;

  return (
    <PageContainer className="max-w-3xl">
      <PageHeader
        title="Your profile"
        description="Update how you appear in the app and manage your password."
      />

      <Card>
        <CardHeader className="flex flex-row items-center gap-4 space-y-0">
          <Avatar className="size-12 rounded-lg">
            <AvatarFallback className="rounded-lg text-base">{initialsOf(user.name)}</AvatarFallback>
          </Avatar>
          <div className="min-w-0 space-y-1">
            <CardTitle className="truncate">{user.name}</CardTitle>
            <CardDescription className="truncate">{user.email}</CardDescription>
          </div>
          <Badge variant={user.role === 'ADMIN' ? 'default' : 'secondary'} className="ml-auto">
            {user.role === 'ADMIN' ? 'Admin' : 'User'}
          </Badge>
        </CardHeader>
        <Separator />
        <CardContent className="grid gap-4 text-sm sm:grid-cols-2">
          <Detail label="Member since" value={formatDate(user.createdAt)} />
          <Detail label="Last sign-in" value={formatDate(user.lastLoginAt)} />
        </CardContent>
      </Card>

      <Card>
        <CardHeader>
          <CardTitle>Display name</CardTitle>
          <CardDescription>Shown in the sidebar, and to the assistant.</CardDescription>
        </CardHeader>
        <CardContent>
          <DisplayNameForm currentName={user.name} email={user.email} />
        </CardContent>
      </Card>

      <Card>
        <CardHeader>
          <CardTitle>Password</CardTitle>
          <CardDescription>
            Changing your password signs you out everywhere else. This tab stays signed in.
          </CardDescription>
        </CardHeader>
        <CardContent>
          <PasswordForm />
        </CardContent>
      </Card>
    </PageContainer>
  );
}

function Detail({ label, value }: { label: string; value: string }) {
  return (
    <div className="space-y-1">
      <p className="text-xs text-muted-foreground">{label}</p>
      <p className="font-medium">{value}</p>
    </div>
  );
}
