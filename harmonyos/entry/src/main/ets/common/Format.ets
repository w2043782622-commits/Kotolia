// Time and size formatting utilities

import { url as UrlKit } from '@kit.ArkTS';

export class Format {
  // Format milliseconds to clock display
  static clock(ms: number): string {
    if (ms <= 0) return '00:00';
    const totalSeconds = Math.floor(ms / 1000);
    const hours = Math.floor(totalSeconds / 3600);
    const minutes = Math.floor((totalSeconds % 3600) / 60);
    const seconds = totalSeconds % 60;
    if (hours > 0) {
      return `${hours.toString().padStart(2, '0')}:${minutes.toString().padStart(2, '0')}:${seconds.toString().padStart(2, '0')}`;
    }
    return `${minutes.toString().padStart(2, '0')}:${seconds.toString().padStart(2, '0')}`;
  }

  // Format timestamp to SRT time format (HH:MM:SS,mmm)
  static srtTime(ms: number): string {
    const totalSeconds = Math.floor(ms / 1000);
    const hours = Math.floor(totalSeconds / 3600);
    const minutes = Math.floor((totalSeconds % 3600) / 60);
    const seconds = totalSeconds % 60;
    const millis = Math.floor(ms % 1000);
    return `${hours.toString().padStart(2, '0')}:${minutes.toString().padStart(2, '0')}:${seconds.toString().padStart(2, '0')},${millis.toString().padStart(3, '0')}`;
  }

  // Format timestamp to ASS time format (H:MM:SS.cc)
  static assTime(ms: number): string {
    const totalSeconds = Math.floor(ms / 1000);
    const hours = Math.floor(totalSeconds / 3600);
    const minutes = Math.floor((totalSeconds % 3600) / 60);
    const seconds = totalSeconds % 60;
    const centis = Math.floor((ms % 1000) / 10);
    return `${hours}:${minutes.toString().padStart(2, '0')}:${seconds.toString().padStart(2, '0')}.${centis.toString().padStart(2, '0')}`;
  }

  // Format file size (bytes to human readable)
  static fileSize(bytes: number): string {
    if (bytes <= 0) return '0 B';
    const units = ['B', 'KB', 'MB', 'GB', 'TB'];
    const unitIndex = Math.floor(Math.log(bytes) / Math.log(1024));
    const value = bytes / Math.pow(1024, unitIndex);
    if (unitIndex === 0) return `${bytes} B`;
    return `${value.toFixed(1)} ${units[unitIndex]}`;
  }

  // Format download speed
  static speed(bytesPerSecond: number): string {
    if (bytesPerSecond <= 0) return '0 B/s';
    return `${Format.fileSize(bytesPerSecond)}/s`;
  }

  // Format remaining time
  static remaining(seconds: number): string {
    if (seconds <= 0) return '--';
    if (seconds < 60) return `${Math.ceil(seconds)}s`;
    const minutes = Math.floor(seconds / 60);
    if (minutes < 60) return `${minutes}m`;
    const hours = Math.floor(minutes / 60);
    return `${hours}h ${minutes % 60}m`;
  }

  // Format duration from seconds
  static duration(seconds: number): string {
    if (seconds <= 0) return '0:00';
    const hours = Math.floor(seconds / 3600);
    const minutes = Math.floor((seconds % 3600) / 60);
    const secs = Math.floor(seconds % 60);
    if (hours > 0) {
      return `${hours}:${minutes.toString().padStart(2, '0')}:${secs.toString().padStart(2, '0')}`;
    }
    return `${minutes}:${secs.toString().padStart(2, '0')}`;
  }

  // Format percentage
  static percent(value: number, total: number): string {
    if (total <= 0) return '0%';
    return `${Math.round((value / total) * 100)}%`;
  }

  // Format count with unit
  static count(n: number, singular: string, plural: string): string {
    return `${n} ${n === 1 ? singular : plural}`;
  }

  // Format date to short display
  static date(timestamp: number): string {
    const date = new Date(timestamp);
    const now = new Date();
    const diffMs = now.getTime() - date.getTime();
    const diffDays = Math.floor(diffMs / (1000 * 60 * 60 * 24));

    if (diffDays === 0) {
      const hours = date.getHours();
      const minutes = date.getMinutes();
      return `${hours.toString().padStart(2, '0')}:${minutes.toString().padStart(2, '0')}`;
    }
    if (diffDays === 1) return 'Yesterday';
    if (diffDays < 7) return `${diffDays} days ago`;
    if (diffDays < 30) return `${Math.floor(diffDays / 7)} weeks ago`;
    const month = date.getMonth() + 1;
    const day = date.getDate();
    return `${month}/${day}`;
  }
}

// URL validation utility
export class WebAddress {
  static isValid(url: string): boolean {
    try {
      const parsed = new UrlKit.URL(url);
      return (parsed.protocol === 'http:' || parsed.protocol === 'https:') &&
             !parsed.username && !parsed.password;
    } catch {
      return false;
    }
  }

  static normalize(url: string): string {
    if (!url) return '';
    if (!url.startsWith('http://') && !url.startsWith('https://')) {
      return `https://${url}`;
    }
    return url;
  }

  static domain(url: string): string {
    try {
      return new UrlKit.URL(url).hostname;
    } catch {
      return '';
    }
  }

  static searchUrl(query: string, engine: string): string {
    const engines: Record<string, string> = {
      'bing': `https://www.bing.com/search?q=${encodeURIComponent(query)}`,
      'baidu': `https://www.baidu.com/s?wd=${encodeURIComponent(query)}`,
      'google': `https://www.google.com/search?q=${encodeURIComponent(query)}`,
      'duckduckgo': `https://duckduckgo.com/?q=${encodeURIComponent(query)}`
    };
    return engines[engine] || engines['bing'];
  }
}

