'use strict';

const LIMIT = 3;
const TTL = 15 * 60 * 1000;

// Pure transaction step. No prompt, response or device ID is stored.
function updateQuota(data = {}, operation, id, now = Date.now()) {
  const count = Number(data.completedCount ?? 0);
  if (!Number.isSafeInteger(count) || count < 0) {
    throw new Error('Invalid AI usage counter');
  }
  let completedCount = Math.min(LIMIT, count);
  const completedIds = Array.isArray(data.completedIds)
    ? data.completedIds.slice(0, LIMIT) : [];
  const reservations = {};
  for (const [key, time] of Object.entries(data.reservations ?? {})) {
    if (/^[A-Za-z0-9_-]{12,80}$/.test(key) && Number.isFinite(time) &&
        time <= now && now - time < TTL && !completedIds.includes(key)) {
      reservations[key] = time;
    }
  }
  const response = {};
  const active = Object.hasOwn(reservations, id);
  const done = completedIds.includes(id);
  const used = () => completedCount + Object.keys(reservations).length;
  if (operation === 'reserve') {
    response.duplicate = active || done;
    response.allowed = !done && (active || used() < LIMIT);
    if (response.allowed && !active) reservations[id] = now;
  } else if (operation === 'complete') {
    if (active && completedCount < LIMIT) {
      completedCount++;
      completedIds.push(id);
      delete reservations[id];
    }
    response.completed = completedIds.includes(id);
  } else if (operation === 'release') {
    delete reservations[id];
  }
  return {
    state: {completedCount, completedIds, reservations},
    response: {
      ...response,
      usedCount: used(),
      completedCount,
      remaining: Math.max(0, LIMIT - used()),
      limit: LIMIT,
    },
  };
}

module.exports = {updateQuota};
