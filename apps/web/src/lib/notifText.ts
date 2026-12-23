import type { NotificationDTO } from '@f2s/shared';

/** One place that words every notification, so the bell, toasts and push all say the same thing. */
export function notificationText(n: NotificationDTO): string {
  const who = n.actor?.name ?? 'Someone';
  switch (n.type) {
    case 'pair_request':
      return `${who} wants to pair with you`;
    case 'pair_accepted':
      return `${who} accepted your request. You're paired!`;
    case 'game_invite':
      return `${who} invited you to play`;
    case 'free_together':
      return 'You both have time to spend together';
    case 'reaction':
      return n.data.reaction === 'heart' ? `${who} sent you a heart` : `${who} waved at you`;
    case 'invite_joined':
      return `${n.data.inviteeName ?? 'Someone'} joined with your invite link`;
    case 'unpaired':
      return `${who} ended your pair`;
    case 'system':
      return n.data.message ?? 'Update from Pairzee';
  }
}
