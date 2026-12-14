import { Injectable, inject, signal } from '@angular/core';
import { Router } from '@angular/router';
import { Subscription } from 'rxjs';
import { ApiService } from './api.service';
import { AppNotification } from './models';
import { RealtimeService } from './realtime.service';
import { ToastService } from './toast.service';

/**
 * The console's notification inbox (the bell). New ones arrive live over SignalR. When the console tab
 * is in the background, a Windows/macOS desktop notification is shown too (if the user allowed it),
 * so store staff don't miss an order while working in another window.
 */
@Injectable({ providedIn: 'root' })
export class NotificationsService {
  private api = inject(ApiService);
  private rt = inject(RealtimeService);
  private toast = inject(ToastService);
  private router = inject(Router);
  private sub?: Subscription;

  readonly unread = signal(0);
  readonly items = signal<AppNotification[]>([]);
  readonly loading = signal(false);
  readonly desktopPermission = signal<NotificationPermission | 'unsupported'>(
    'Notification' in window ? Notification.permission : 'unsupported');

  start() {
    if (this.sub) return;
    this.refreshCount();
    this.sub = this.rt.notification$.subscribe(n => {
      if (this.items().some(x => x.id === n.id)) return;
      this.items.update(list => [n, ...list]);
      this.unread.update(c => c + 1);
      // The order desk already chimes and shows "New order"; don't double up on that page.
      if (!(n.kind === 'order.new' && this.router.url.startsWith('/store'))) this.toast.info(`${n.title}: ${n.body}`);
      if (document.hidden) this.desktop(n);
    });
  }

  stop() {
    this.sub?.unsubscribe();
    this.sub = undefined;
    this.items.set([]);
    this.unread.set(0);
  }

  async refreshCount() {
    try { this.unread.set((await this.api.unreadNotifications()).count); } catch { /* offline */ }
  }

  async load() {
    this.loading.set(true);
    try {
      const page = await this.api.notifications();
      this.items.set(page.items);
      this.unread.set(page.items.filter(n => !n.read).length);
    } finally { this.loading.set(false); }
  }

  async open(n: AppNotification) {
    if (!n.read) {
      n.read = true;
      this.items.update(l => [...l]);
      this.unread.update(c => Math.max(0, c - 1));
      this.api.readNotification(n.id).catch(() => {});
    }
    if (n.orderId) await this.router.navigate(['/orders', n.orderId]);
    else if (n.kind === 'order.new') await this.router.navigate(['/store']);
  }

  async markAllRead() {
    this.items.update(l => l.map(n => ({ ...n, read: true })));
    this.unread.set(0);
    await this.api.readAllNotifications().catch(() => {});
  }

  /** Asks the browser for permission to show desktop notifications. Must be called from a click. */
  async enableDesktop() {
    if (!('Notification' in window)) return;
    this.desktopPermission.set(await Notification.requestPermission());
    if (this.desktopPermission() === 'granted') {
      new Notification('Ojas Console', { body: 'Desktop alerts are on. You will see new orders even when this tab is in the background.', icon: '/icon-192.png' });
    }
  }

  private desktop(n: AppNotification) {
    if (this.desktopPermission() !== 'granted') return;
    const d = new Notification(n.title, { body: n.body, icon: '/icon-192.png', tag: n.id });
    d.onclick = () => { window.focus(); this.open(n); d.close(); };
  }
}
