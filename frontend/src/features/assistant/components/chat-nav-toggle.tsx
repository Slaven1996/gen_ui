import { useState } from 'react';
import { PanelRight } from 'lucide-react';
import { Button } from '@/components/ui/button';
import {
  Sheet,
  SheetContent,
  SheetDescription,
  SheetHeader,
  SheetTitle,
  SheetTrigger,
} from '@/components/ui/sheet';
import { useChatNavInline } from '../hooks/use-chat-nav-inline';
import { setChatListOpen, useChatListOpen } from '../store/assistant-preferences';
import { ChatNav } from './chat-nav';

/**
 * The header's button for the list of chats, on the Assistant page. With room
 * for it, it shows or hides the page's panel; on a narrower screen it opens
 * the list as a sheet.
 */
export function ChatNavToggle() {
  const inline = useChatNavInline();
  const listOpen = useChatListOpen();
  const [sheetOpen, setSheetOpen] = useState(false);

  if (inline) {
    const label = listOpen ? 'Hide chats' : 'Show chats';
    return (
      <Button
        variant="ghost"
        size="icon"
        className="size-9"
        aria-label={label}
        aria-expanded={listOpen}
        title={label}
        onClick={() => setChatListOpen(!listOpen)}
      >
        <PanelRight />
      </Button>
    );
  }

  return (
    <Sheet open={sheetOpen} onOpenChange={setSheetOpen}>
      <SheetTrigger asChild>
        <Button variant="ghost" size="icon" className="size-9" aria-label="Show chats" title="Show chats">
          <PanelRight />
        </Button>
      </SheetTrigger>
      <SheetContent showCloseButton={false} className="w-72 gap-0 bg-sidebar text-sidebar-foreground">
        <SheetHeader className="sr-only">
          <SheetTitle>Chats</SheetTitle>
          <SheetDescription>Your chats with the assistant.</SheetDescription>
        </SheetHeader>
        <ChatNav onNavigate={() => setSheetOpen(false)} />
      </SheetContent>
    </Sheet>
  );
}
