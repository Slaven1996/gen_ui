import { memo } from 'react';
import { isFormToolPart } from '@gen-ui/shared';
import { rendererFor } from '../lib/tool-renderers';
import type { GenUIToolPart } from '../types';
import { FormPartView } from './form-part-view';
import { ListToolCard } from './list-tool-card';
import { ToolError } from './tool-error';
import { ToolSkeleton } from './tool-skeleton';

interface ToolPartViewProps {
  conversationId: string;
  part: GenUIToolPart;
  streaming?: boolean;
}

/**
 * A tool call as a component: a skeleton while it is written, then its view
 * and "Open in new tab". `streaming`: the answer holding it is still arriving.
 *
 * Memoized on the part's fields (`sameCall`): while the answer streams, every
 * chunk hands each of its parts over as a new object, but a call already
 * written keeps its `input` and `output`, so its table or chart isn't drawn
 * again for every word of the text after it.
 */
export const ToolPartView = memo(function ToolPartView({ conversationId, part, streaming = false }: ToolPartViewProps) {
  if (isFormToolPart(part)) return <FormPartView conversationId={conversationId} part={part} streaming={streaming} />;
  const renderer = rendererFor(part);
  switch (part.state) {
    case 'input-streaming':
      return <ToolSkeleton label={renderer.pending} />;
    case 'output-error':
      return <ToolError message={part.errorText} />;
    default: {
      const call = {
        conversationId,
        toolCallId: part.toolCallId,
        done: part.state === 'output-available' && !streaming,
      };
      // The query is complete, so the view can fetch while the server still runs the tool.
      return <ListToolCard renderer={renderer} input={part.input} call={call} />;
    }
  }
}, sameCall);

/**
 * The same call in the same state: compares what the view is drawn from, not
 * the part object itself. A recorded form outcome replaces `output`, so it
 * still shows.
 */
function sameCall(prev: ToolPartViewProps, next: ToolPartViewProps): boolean {
  return (
    prev.conversationId === next.conversationId &&
    prev.streaming === next.streaming &&
    prev.part.state === next.part.state &&
    prev.part.input === next.part.input &&
    prev.part.output === next.part.output &&
    prev.part.errorText === next.part.errorText
  );
}
