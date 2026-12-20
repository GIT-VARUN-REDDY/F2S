import { z } from 'zod';
import { conflict } from './errors';

const coordinate = z.number().finite().min(0).max(1);
export const yourTurnDrawingSchema = z.object({
  strokes: z.array(z.object({
    points: z.array(z.tuple([coordinate, coordinate])).min(1).max(128),
  }).strict()).min(1).max(64),
}).strict().refine(
  (drawing) => drawing.strokes.reduce((total, stroke) => total + stroke.points.length, 0) <= 2048,
  { message: 'A drawing can have up to 2,048 points', path: ['strokes'] },
);

export type YourTurnDrawing = z.infer<typeof yourTurnDrawingSchema>;

export const yourTurnSubmissionSchema = z.object({
  pairId: z.string().regex(/^[a-f0-9]{24}$/),
  day: z.string().regex(/^\d{4}-\d{2}-\d{2}$/),
  drawing: yourTurnDrawingSchema,
}).strict();

export type YourTurnSubmission = z.infer<typeof yourTurnSubmissionSchema>;
export type YourTurnScope = { pairId: string; memberId: string; partnerId: string };

const DAY_MS = 24 * 60 * 60 * 1000;
const prompts = [
  'Draw half a picture of your dream little hideaway.',
  'Draw half a creature you would adopt together.',
  'Draw half a poster for a movie about the two of you.',
  'Draw half a window looking onto an imaginary place.',
  'Draw half a snack you would invent together.',
  'Draw half a map to a ridiculous hidden treasure.',
  'Draw half a souvenir from a trip you would take together.',
] as const;

export function yourTurnRound(now: Date) {
  const today = Math.floor(now.getTime() / DAY_MS);
  return {
    day: now.toISOString().slice(0, 10),
    prompt: prompts[today % prompts.length]!,
    // Retrieval only supports today's round. This deadline also limits how
    // long any unrevealed or revealed drawings are retained by the database.
    expiresAt: new Date((today + 7) * DAY_MS),
  };
}

export function assertYourTurnRound(scope: YourTurnScope, currentDay: string, input: YourTurnSubmission) {
  if (input.pairId !== scope.pairId) {
    throw conflict('This drawing belongs to a different pair. Open Your Turn again.', 'YOUR_TURN_PAIR_CHANGED');
  }
  if (input.day !== currentDay) {
    throw conflict('A new drawing round has started. Open Your Turn again.', 'YOUR_TURN_DAY_CHANGED');
  }
}

export function yourTurnContributionId(pairId: string, day: string, memberId: string) {
  return `${pairId}:${day}:${memberId}`;
}

export function yourTurnResponse(
  scope: YourTurnScope,
  round: Pick<ReturnType<typeof yourTurnRound>, 'day' | 'prompt'>,
  drawings: ReadonlyMap<string, YourTurnDrawing>,
) {
  const ownDrawing = drawings.get(yourTurnContributionId(scope.pairId, round.day, scope.memberId)) ?? null;
  const other = drawings.get(yourTurnContributionId(scope.pairId, round.day, scope.partnerId)) ?? null;
  return {
    pairId: scope.pairId,
    day: round.day,
    prompt: round.prompt,
    submitted: ownDrawing !== null,
    partnerSubmitted: other !== null,
    ownDrawing,
    partnerDrawing: ownDrawing ? other : null,
  };
}
