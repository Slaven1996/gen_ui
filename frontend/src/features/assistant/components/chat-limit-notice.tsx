import { Link } from '@tanstack/react-router';
import { Button } from '@/components/ui/button';
import { cn } from '@/lib/utils';

/**
 * Above the composer once the chat is nearly full; in its place once it is
 * full (the server takes no more questions in it). Either way, a way to a new chat.
 */
export function ChatLimitNotice({ full }: { full: boolean }) {
  return (
    <div
      className={cn(
        'flex flex-wrap items-center justify-between gap-2 rounded-md border px-3 py-2 text-sm',
        full ? 'border-destructive/40' : 'text-muted-foreground',
      )}
      role={full ? 'alert' : 'status'}
    >
      <p className={full ? 'text-destructive' : undefined}>
        {full ? 'This chat is full. Start a new chat to continue.' : 'This chat is almost full. Start a new chat soon.'}
      </p>
      <Button size="sm" variant="outline" asChild>
        <Link to="/assistant" search={{}}>
          New chat
        </Link>
      </Button>
    </div>
  );
}
