// =====================================================================
//  Turning numbers and dates into short text for the screen
//  (used by both windows)
// =====================================================================

// 2048 -> "2 KB", 3500000 -> "3.3 MB", 236039904 -> "225 MB", 21474836480 -> "20.0 GB"
export function formatBytes(bytes) {
  if (bytes < 1024 ** 2) return Math.max(1, Math.round(bytes / 1024)) + ' KB';
  if (bytes < 1024 ** 3) return (bytes / 1024 ** 2).toFixed(bytes < 10 * 1024 ** 2 ? 1 : 0) + ' MB';
  return (bytes / 1024 ** 3).toFixed(1) + ' GB';
}

// 24144575 -> "24.1M", 3470 -> "3.5k", 222 -> "222"
export function shortNumber(number) {
  if (number >= 1e6) return (number / 1e6).toFixed(1).replace(/\.0$/, '') + 'M';
  if (number >= 1e3) return (number / 1e3).toFixed(1).replace(/\.0$/, '') + 'k';
  return String(number);
}

// Context lengths are counted in 1024s: 262144 -> "256K", 1048576 -> "1M"
export function contextText(tokens) {
  if (tokens >= 1024 ** 2) return +(tokens / 1024 ** 2).toFixed(1) + 'M';
  return Math.round(tokens / 1024) + 'K';
}

// "2026-12-09T11:43:14Z" -> "just now", "5 min ago", "3 h ago", "yesterday", "3 days ago", "2 months ago"
export function timeAgo(iso) {
  const time = Date.parse(iso);
  if (!time) return '';
  const minutes = Math.floor((Date.now() - time) / 60000);
  if (minutes < 1) return 'just now';
  if (minutes < 60) return `${minutes} min ago`;
  const hours = Math.floor(minutes / 60);
  if (hours < 24) return `${hours} h ago`;
  const days = Math.floor(hours / 24);
  if (days === 1) return 'yesterday';
  if (days < 31) return `${days} days ago`;
  const plural = (count, word) => `${count} ${word}${count === 1 ? '' : 's'} ago`;
  if (days < 365) return plural(Math.max(1, Math.round(days / 30)), 'month');
  return plural(Math.round(days / 365), 'year');
}
