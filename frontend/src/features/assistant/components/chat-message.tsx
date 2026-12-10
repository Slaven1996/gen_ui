import { memo } from 'react';
import { isStaticToolUIPart, isTextUIPart } from 'ai';
import {
  ASSISTANT_MODELS,
  AssistantModelSchema,
  isHelperToolPart,
  type GenUIMessage,
  type GenUIMetadata,
} from '@gen-ui/shared';
import { isVisiblePart } from '../lib/visible-parts';
import { MessageMarkdown } from './message-markdown';
import { MessageReasoning } from './message-reasoning';
import { ToolPartView } from './tool-part-view';
import { ToolStatusLine } from './tool-status-line';

/**
 * One message, rendered purely from its parts, so a restored conversation
 * looks as it did. The parts come from the model [AI]: its text, its
 * reasoning summary, and its tool calls. How each part looks is fixed [app].
 * `streaming`: this is the answer still arriving (a form in it waits for it).
 * `conversationId`: the chat it belongs to, which its tool calls link and report to.
 *
 * Memoized: the thread renders again on every streamed chunk and every key
 * typed in the composer, but only the answer that is arriving gets a new
 * `message` object. The earlier ones, with their tables and charts, are skipped.
 */
export const ChatMessage = memo(function ChatMessage({
  conversationId,
  message,
  streaming = false,
}: {
  conversationId: string;
  message: GenUIMessage;
  streaming?: boolean;
}) {
  if (message.role === 'user') {
    const text = message.parts
      .filter(isTextUIPart)
      .map((part) => part.text)
      .join('\n');
    return (
      <div className="flex justify-end">
        <div className="max-w-[85%] rounded-2xl rounded-br-sm bg-primary px-3.5 py-2 text-sm whitespace-pre-wrap text-primary-foreground">
          {text}
        </div>
      </div>
    );
  }

  // Nothing to show yet (or only lookups Claude made for itself): the thread says it is thinking.
  if (streaming && !message.parts.some(isVisiblePart)) return null;

  // An answer keeps the mode it was given in, whatever the toggle says now.
  const generateUi = message.metadata?.generateUi !== false;
  const model = answeredBy(message.metadata);

  return (
    <div className="space-y-3">
      {message.parts.map((part, index) => {
        if (part.type === 'text') return <MessageMarkdown key={index}>{part.text}</MessageMarkdown>;
        if (part.type === 'reasoning') {
          return part.text.trim() ? <MessageReasoning key={index} text={part.text} /> : null;
        }
        // Saved with the answer and read again by Claude, but never drawn.
        if (isHelperToolPart(part)) return null;
        if (isStaticToolUIPart(part)) {
          return generateUi ? (
            <ToolPartView key={part.toolCallId} conversationId={conversationId} part={part} streaming={streaming} />
          ) : (
            <ToolStatusLine key={part.toolCallId} conversationId={conversationId} part={part} streaming={streaming} />
          );
        }
        return null;
      })}
      {message.metadata?.finishReason === 'content-filter' && (
        <p className="text-xs text-muted-foreground">The model declined to complete this request.</p>
      )}
      {message.metadata?.finishReason === 'length' && (
        <p className="text-xs text-muted-foreground">The response hit the length limit and was cut short.</p>
      )}
      {model && <p className="text-[11px] text-muted-foreground">{model}</p>}
    </div>
  );
});

/** "Claude Haiku 5.5 · high effort", from the metadata saved with the answer. */
function answeredBy(metadata: GenUIMetadata | undefined): string | undefined {
  if (!metadata?.model) return undefined;
  const known = AssistantModelSchema.safeParse(metadata.model);
  const name = known.success ? ASSISTANT_MODELS[known.data].label : metadata.model;
  if (metadata.effort === 'off') return `${name} · no thinking`;
  return metadata.effort ? `${name} · ${metadata.effort} effort` : name;
}
