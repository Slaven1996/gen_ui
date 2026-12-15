import { infiniteQueryOptions, keepPreviousData } from '@tanstack/react-query';
import type { ConversationList, ListConversationsQueryInput } from '@gen-ui/shared';
import { http } from '@/lib/api/http';

/*
 * The signed-in user's chats, for the list beside the chat. A chat's messages
 * are not here: the chat store loads them into the chat itself
 * (store/chat-store.ts), since `useChat` owns them from then on.
 */

export const conversationKeys = {
  all: ['conversations'] as const,
  list: ['conversations', 'list'] as const,
};

const PAGE_SIZE = 30;

/** Latest activity first, a page at a time as the list scrolls; `search` keeps those with it in their title. */
export const conversationsQueryOptions = (search?: string) =>
  infiniteQueryOptions({
    queryKey: [...conversationKeys.list, { search }] as const,
    queryFn: async ({ pageParam }) => {
      const params: ListConversationsQueryInput = { page: pageParam, pageSize: PAGE_SIZE, search };
      return (await http.get<ConversationList>('/ai/conversations', { params })).data;
    },
    initialPageParam: 1,
    getNextPageParam: (last) => (last.page * last.pageSize < last.total ? last.page + 1 : undefined),
    // Keep the list on screen while a new search loads.
    placeholderData: keepPreviousData,
  });
