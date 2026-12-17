/**
 * Level state after `gainedXp` more XP than at import. Uses the level table frozen in the outcome,
 * so the replay can animate level-ups without asking the server.
 */
export const levelStateAt = (outcome, gainedXp = 0) => {
  const { previousTotalXp, levels } = outcome.progression;
  const total = previousTotalXp + Math.max(0, gainedXp);
  let index = 0;
  while (index + 1 < levels.length && levels[index + 1].totalXpRequired <= total) index += 1;
  const current = levels[index];
  const next = levels[index + 1];
  const nextLevelXp = next ? next.totalXpRequired - current.totalXpRequired : 1;
  const currentLevelXp = total - current.totalXpRequired;
  return {
    level: current.level,
    currentLevelXp,
    nextLevelXp,
    progressToNextLevel: Math.min(1, Math.max(0, currentLevelXp / nextLevelXp)),
    totalXp: total
  };
};
