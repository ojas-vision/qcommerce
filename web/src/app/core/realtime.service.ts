import { Injectable, inject, signal } from '@angular/core';
import { HubConnection, HubConnectionBuilder, HubConnectionState, LogLevel } from '@microsoft/signalr';
import { Subject } from 'rxjs';
import { AuthService } from './auth.service';
import { API_URL } from './config';
import { AppNotification, OrderEvent, RiderLocationEvent } from './models';

/**
 * One SignalR connection to /hubs/orders for the whole app. The server decides which events this user
 * receives from their roles (admins get everything, store staff get their store). Pages subscribe to
 * orderUpdated$ and refetch what they show.
 */
@Injectable({ providedIn: 'root' })
export class RealtimeService {
  private auth = inject(AuthService);
  private hub: HubConnection | null = null;
  private joined = new Set<string>();

  readonly connected = signal(false);
  readonly orderUpdated$ = new Subject<OrderEvent>();
  readonly riderLocation$ = new Subject<RiderLocationEvent>();
  readonly notification$ = new Subject<AppNotification>();

  async start() {
    if (this.hub) return;
    this.hub = new HubConnectionBuilder()
      .withUrl(`${API_URL}/hubs/orders`, {
        accessTokenFactory: async () => {
          if (this.auth.isAccessTokenExpired()) await this.auth.refresh();
          return this.auth.accessToken ?? '';
        },
      })
      .withAutomaticReconnect([0, 2000, 5000, 10000, 30000])
      .configureLogging(LogLevel.Warning)
      .build();

    this.hub.on('orderUpdated', (e: OrderEvent) => this.orderUpdated$.next(e));
    this.hub.on('riderLocation', (e: RiderLocationEvent) => this.riderLocation$.next(e));
    this.hub.on('notification', (n: AppNotification) => this.notification$.next(n));
    this.hub.onreconnecting(() => this.connected.set(false));
    this.hub.onreconnected(async () => {
      this.connected.set(true);
      for (const id of this.joined) await this.hub?.invoke('JoinOrder', id).catch(() => {});
    });
    this.hub.onclose(() => this.connected.set(false));

    try {
      await this.hub.start();
      this.connected.set(true);
    } catch {
      // The API may be asleep (Render free plan). Try again shortly.
      this.hub = null;
      setTimeout(() => this.auth.isLoggedIn() && this.start(), 10_000);
    }
  }

  async stop() {
    this.joined.clear();
    await this.hub?.stop();
    this.hub = null;
    this.connected.set(false);
  }

  /** Subscribe to one order's live updates, including rider location. */
  async joinOrder(orderId: string) {
    this.joined.add(orderId);
    if (this.hub?.state === HubConnectionState.Connected) await this.hub.invoke('JoinOrder', orderId).catch(() => {});
  }

  async leaveOrder(orderId: string) {
    this.joined.delete(orderId);
    if (this.hub?.state === HubConnectionState.Connected) await this.hub.invoke('LeaveOrder', orderId).catch(() => {});
  }
}
