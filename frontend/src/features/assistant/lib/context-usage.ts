import { latestContextSize, type GenUIMessage } from '@gen-ui/shared';

/** From this share of the limit on, the meter turns red and the chat suggests a new one. */
export const NEARLY_FULL = 0.8;

/**
 * How full the chat is, from 0 to 1: the latest answer's size against the
 * limit it was measured with. At 1 the server takes no more questions in it.
 * `undefined` until an answer has a size.
 */
export function contextShare(messages: GenUIMessage[]): number | undefined {
  const size = latestContextSize(messages);
  return size === undefined ? undefined : Math.min(size.tokens / size.limit, 1);
}
