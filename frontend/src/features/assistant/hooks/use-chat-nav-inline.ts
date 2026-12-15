import { useSyncExternalStore } from 'react';

/** Tailwind's `xl`: room for both sidebars and a chat wide enough for its tables. */
const wideScreen = window.matchMedia('(min-width: 80rem)');

function subscribe(onChange: () => void): () => void {
  wideScreen.addEventListener('change', onChange);
  return () => wideScreen.removeEventListener('change', onChange);
}

/** Whether the list of chats fits beside the chat; otherwise it opens as a sheet. */
export function useChatNavInline(): boolean {
  return useSyncExternalStore(subscribe, () => wideScreen.matches);
}
