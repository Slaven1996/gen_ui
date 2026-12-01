import { CHAT_FULL_CODE } from '@gen-ui/shared';

interface ChatErrorBody {
  message?: string | string[];
  code?: string;
}

/** The transport surfaces the raw response body as the error's message; its JSON, when it is JSON. */
function errorBody(error: Error): ChatErrorBody | undefined {
  try {
    return JSON.parse(error.message) as ChatErrorBody;
  } catch {
    return undefined;
  }
}

/** The API's message when there is one. */
export function describeChatError(error: Error): string {
  const message = errorBody(error)?.message;
  if (Array.isArray(message)) return message.join('. ');
  if (message) return message;
  return error.message || 'The assistant is unavailable right now.';
}

/** The server refused the question because the chat is full: offer a new chat, not Try again. */
export function isChatFullError(error: Error): boolean {
  return errorBody(error)?.code === CHAT_FULL_CODE;
}
