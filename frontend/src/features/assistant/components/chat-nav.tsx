import { useMemo, useState } from 'react';
import { useInfiniteQuery } from '@tanstack/react-query';
import { Link, useSearch } from '@tanstack/react-router';
import { Plus } from 'lucide-react';
import type { ConversationSummary } from '@gen-ui/shared';
import { SearchFilter } from '@/components/filters/search-filter';
import { Button } from '@/components/ui/button';
import {
  SidebarContent,
  SidebarGroup,
  SidebarHeader,
  SidebarMenu,
  SidebarMenuSkeleton,
} from '@/components/ui/sidebar';
import { conversationsQueryOptions } from '../api/queries';
import { useChatActions } from '../hooks/use-chat-actions';
import { useLoadMore } from '../hooks/use-load-more';
import { ChatNavItem } from './chat-nav-item';

/**
 * The chats, on the right of the Assistant page: "New chat" and a search by
 * title, then the user's chats, latest activity first, in a list that scrolls
 * on its own and loads more near its end. It fills the column it is put in: the
 * page's panel, or the sheet on a narrow screen, which closes on `onNavigate`
 * (a chat or "New chat" was picked).
 */
export function ChatNav({ onNavigate }: { onNavigate?: () => void }) {
  const { chat: openId } = useSearch({ strict: false });
  const [search, setSearch] = useState<string>();

  const list = useInfiniteQuery(conversationsQueryOptions(search));
  const { actions, dialogs } = useChatActions(openId);
  const { rootRef, sentinelRef } = useLoadMore<HTMLDivElement, HTMLDivElement>(
    list.fetchNextPage,
    list.hasNextPage && !list.isFetchingNextPage,
  );
  const chats = useMemo(() => uniqueById(list.data?.pages.flatMap((page) => page.items) ?? []), [list.data]);

  return (
    <>
      <SidebarHeader>
        <Button asChild className="w-full">
          <Link to="/assistant" search={{}} onClick={onNavigate}>
            <Plus />
            New chat
          </Link>
        </Button>
        <SearchFilter value={search} onChange={setSearch} placeholder="Search chats" className="sm:w-full" />
      </SidebarHeader>

      <SidebarContent ref={rootRef}>
        <SidebarGroup className="pt-0">
          {list.isPending ? (
            <div aria-hidden>
              <SidebarMenuSkeleton />
              <SidebarMenuSkeleton />
              <SidebarMenuSkeleton />
            </div>
          ) : list.isError ? (
            <p className="px-2 py-1.5 text-xs text-muted-foreground">
              Couldn't load your chats.{' '}
              <button type="button" className="underline underline-offset-2" onClick={() => void list.refetch()}>
                Retry
              </button>
            </p>
          ) : chats.length === 0 ? (
            <p className="px-2 py-1.5 text-xs text-muted-foreground">{search ? 'No chats match.' : 'No chats yet.'}</p>
          ) : (
            <SidebarMenu>
              {chats.map((chat) => (
                <ChatNavItem
                  key={chat.id}
                  chat={chat}
                  active={chat.id === openId}
                  actions={actions}
                  onNavigate={onNavigate}
                />
              ))}
            </SidebarMenu>
          )}
          <div ref={sentinelRef} aria-hidden className="h-px" />
          {list.isFetchingNextPage && <SidebarMenuSkeleton />}
        </SidebarGroup>
      </SidebarContent>
      {dialogs}
    </>
  );
}

/** A chat can move up between two pages being read (offset paging); keep its first place. */
function uniqueById(items: ConversationSummary[]): ConversationSummary[] {
  const seen = new Set<string>();
  return items.filter((item) => !seen.has(item.id) && seen.add(item.id));
}
