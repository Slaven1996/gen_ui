import { ASSISTANT_MODELS, AssistantModelSchema, EffortSchema, type Effort } from '@gen-ui/shared';
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from '@/components/ui/select';
import { Tooltip, TooltipContent, TooltipTrigger } from '@/components/ui/tooltip';
import { setAssistantEffort, setAssistantModel, useAssistantEffort, useAssistantModel } from '../store/assistant-preferences';

const EFFORT_LABELS: Record<Effort, string> = {
  off: 'No thinking',
  low: 'Low effort',
  medium: 'Medium effort',
  high: 'High effort',
};

/**
 * Which Claude model answers the next message, and how hard it works. Both
 * are remembered in this browser and sent with every request. The model
 * picker shows only when there is more than one model. The effort picker
 * (with "No thinking" as its lowest choice) is hidden for a model without
 * effort levels.
 */
export function ModelSettings() {
  const model = useAssistantModel();
  const effort = useAssistantEffort();
  const { effort: hasEffort } = ASSISTANT_MODELS[model];

  return (
    <div className="flex flex-wrap items-center gap-2">
      {AssistantModelSchema.options.length > 1 && (
        <Select value={model} onValueChange={(value) => setAssistantModel(AssistantModelSchema.parse(value))}>
          <SelectTrigger size="sm" className="text-xs" aria-label="Model">
            <SelectValue />
          </SelectTrigger>
          <SelectContent>
            {AssistantModelSchema.options.map((id) => (
              <SelectItem key={id} value={id} className="text-xs">
                {ASSISTANT_MODELS[id].label}
              </SelectItem>
            ))}
          </SelectContent>
        </Select>
      )}

      {hasEffort ? (
        <Select value={effort} onValueChange={(value) => setAssistantEffort(EffortSchema.parse(value))}>
          <Tooltip>
            <TooltipTrigger
              asChild
              onFocus={(event) => {
                if (!event.currentTarget.matches(':focus-visible')) event.preventDefault();
              }}
            >
              <SelectTrigger size="sm" className="text-xs" aria-label="Effort level">
                <SelectValue />
              </SelectTrigger>
            </TooltipTrigger>
            <TooltipContent className="max-w-64">
              How hard the assistant works on an answer. “No thinking” is the fastest and is enough for simple
              questions. Higher effort takes longer, but is better for harder ones.
            </TooltipContent>
          </Tooltip>
          <SelectContent>
            {EffortSchema.options.map((level) => (
              <SelectItem key={level} value={level} className="text-xs">
                {EFFORT_LABELS[level]}
              </SelectItem>
            ))}
          </SelectContent>
        </Select>
      ) : (
        <span className="text-xs text-muted-foreground">No effort levels</span>
      )}
    </div>
  );
}
