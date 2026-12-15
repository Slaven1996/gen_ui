import { createFileRoute } from '@tanstack/react-router';
import { z } from 'zod';
import { Sidebar } from '@/components/ui/sidebar';
import { ChatNav } from '@/features/assistant/components/chat-nav';
import { ChatThread } from '@/features/assistant/components/chat-thread';
import { useChatNavInline } from '@/features/assistant/hooks/use-chat-nav-inline';
import { useChatListOpen } from '@/features/assistant/store/assistant-preferences';
import { searchSchema } from '@/lib/search';

/** `chat`: the open chat; without it, a new one (it gets its id here once its first message is sent). */
const assistantSearch = z.object({
  chat: z.uuid().optional(),
});

export const Route = createFileRoute('/_authenticated/assistant')({
  staticData: { title: 'Assistant' },
  validateSearch: searchSchema(assistantSearch),
  component: AssistantPage,
});

/**
 * The assistant: one of the signed-in user's chats, or a new one, with the
 * list of chats in a panel on the right. The header's button (ChatNavToggle)
 * hides the panel, or opens the list as a sheet where there is no room for it.
 */
function AssistantPage() {
  const { chat } = Route.useSearch();
  const inline = useChatNavInline();
  const listOpen = useChatListOpen();

  return (
    <div className="flex h-[calc(100svh-3.5rem)]">
      <div className="mx-auto flex max-w-5xl min-w-0 flex-1 flex-col">
        <ChatThread chatId={chat} />
      </div>
      {inline && listOpen && (
        // `none`: a plain column, so the app sidebar's state and Ctrl+B don't reach it.
        <Sidebar collapsible="none" role="complementary" aria-label="Chats" className="shrink-0 border-l">
          <ChatNav />
        </Sidebar>
      )}
    </div>
  );
}
