import { Tooltip, TooltipContent, TooltipTrigger } from '@/components/ui/tooltip';
import { cn } from '@/lib/utils';
import { NEARLY_FULL } from '../lib/context-usage';

/**
 * How full this chat is, as a percentage of its limit (`contextShare`): what
 * the last answer sent to Claude plus what it wrote. Red from NEARLY_FULL.
 * Hovering the bar or the text explains it in plain words.
 */
export function ContextMeter({ share }: { share: number }) {
  const percent = Math.round(share * 100);

  return (
    <Tooltip>
      <TooltipTrigger asChild>
        <div className="flex items-center gap-2 text-xs text-muted-foreground">
          <div
            role="meter"
            aria-label="Chat used"
            aria-valuemin={0}
            aria-valuemax={100}
            aria-valuenow={percent}
            className="h-1.5 w-16 overflow-hidden rounded-full bg-muted"
          >
            <div
              className={cn('h-full rounded-full', share >= NEARLY_FULL ? 'bg-destructive' : 'bg-primary')}
              style={{ width: `${share * 100}%` }}
            />
          </div>
          <span>Chat {percent}% full</span>
        </div>
      </TooltipTrigger>
      <TooltipContent className="max-w-64">
        How much of this chat’s memory is used. Your messages, the answers, the data the assistant looks up and its own
        instructions all count. When it’s full, start a new chat.
      </TooltipContent>
    </Tooltip>
  );
}
