import { CurrencyPipe, DatePipe } from '@angular/common';
import { Component, DestroyRef, OnInit, computed, inject, signal } from '@angular/core';
import { takeUntilDestroyed } from '@angular/core/rxjs-interop';
import { FormsModule } from '@angular/forms';
import { RouterLink } from '@angular/router';
import { debounceTime, filter } from 'rxjs';
import { ApiService } from '../core/api.service';
import { AuthService } from '../core/auth.service';
import { OrderStatus, OrderSummary, Store } from '../core/models';
import { RealtimeService } from '../core/realtime.service';
import { ToastService } from '../core/toast.service';

interface Column { status: OrderStatus; title: string; hint: string; }

const COLUMNS: Column[] = [
  { status: 'Placed', title: 'New', hint: 'Accept or reject' },
  { status: 'Accepted', title: 'Accepted', hint: 'Start packing' },
  { status: 'Packing', title: 'Packing', hint: 'Mark ready when bagged' },
  { status: 'ReadyForPickup', title: 'Ready', hint: 'Waiting for rider' },
  { status: 'OutForDelivery', title: 'Out for delivery', hint: 'With the rider' },
];

/** The store's live order board. New orders appear instantly (SignalR) with a chime. */
@Component({
  selector: 'nb-store-desk',
  imports: [CurrencyPipe, DatePipe, FormsModule, RouterLink],
  template: `
    <div class="page">
      <div class="page-head">
        <h1>Order desk</h1>
        @if (isAdmin) {
          <select [ngModel]="storeId()" (ngModelChange)="storeId.set($event); load()" aria-label="Store">
            @for (s of stores(); track s.id) { <option [value]="s.id">{{ s.name }}</option> }
          </select>
        } @else { <span class="muted">🏬 {{ auth.user()?.store?.name }}</span> }
        <span class="row small muted"><span class="live-dot" [class.on]="rt.connected()"></span>{{ rt.connected() ? 'Live' : 'Reconnecting…' }}</span>
        <button class="btn btn-sm" (click)="load()">Refresh</button>
      </div>

      <div class="board">
        @for (col of columns; track col.status) {
          <section class="col">
            <header><h2>{{ col.title }}</h2><span class="count">{{ byStatus()[col.status]?.length ?? 0 }}</span></header>
            <p class="small muted hint">{{ col.hint }}</p>
            @for (o of byStatus()[col.status] ?? []; track o.id) {
              <article class="card ticket" [class.fresh]="fresh().has(o.id)">
                <div class="row"><a class="mono num" [routerLink]="['/orders', o.id]">#{{ o.orderNumber }}</a><span class="spacer"></span>
                  <span class="small muted" [title]="o.createdAt">{{ ago(o.createdAt) }}</span></div>
                <div class="small">{{ o.itemCount }} items · {{ o.total | currency:'INR':'symbol':'1.0-2' }} · {{ o.paymentMethod === 'CashOnDelivery' ? 'Cash' : 'Paid online' }}</div>
                <div class="small muted ellipsis">{{ o.customerName || 'Customer' }} — {{ o.addressText }}</div>
                @if (o.slotType === 'Scheduled' && o.scheduledFor) { <div class="small slot">⏰ Deliver at {{ o.scheduledFor | date:'d MMM, h:mm a' }}</div> }
                @if (o.riderName) { <div class="small rider">🛵 {{ o.riderName }}</div> }
                <div class="row actions">
                  @switch (o.status) {
                    @case ('Placed') {
                      <button class="btn btn-primary btn-sm" [disabled]="busy() === o.id" (click)="act(o, 'accept')">Accept</button>
                      <button class="btn btn-danger btn-sm" [disabled]="busy() === o.id" (click)="reject(o)">Reject</button>
                    }
                    @case ('Accepted') { <button class="btn btn-primary btn-sm" [disabled]="busy() === o.id" (click)="act(o, 'start-packing')">Start packing</button> }
                    @case ('Packing') { <button class="btn btn-accent btn-sm" [disabled]="busy() === o.id" (click)="act(o, 'ready')">Ready for pickup</button> }
                  }
                </div>
              </article>
            } @empty { <div class="empty small">Nothing here</div> }
          </section>
        }
      </div>
    </div>
  `,
  styles: `
    .board { display: grid; grid-template-columns: repeat(5, minmax(210px, 1fr)); gap: 12px; overflow-x: auto; align-items: start; }
    .col { background: #EEF1EA; border-radius: 14px; padding: 10px; min-height: 300px; }
    .col header { display: flex; align-items: center; gap: 8px; padding: 2px 4px; }
    .count { background: #fff; border-radius: 999px; padding: 0 8px; font-weight: 700; font-size: 12px; }
    .hint { margin: 2px 4px 8px; }
    .ticket { padding: 10px 12px; margin-bottom: 8px; display: grid; gap: 4px; transition: box-shadow .3s; }
    .ticket.fresh { box-shadow: 0 0 0 2px var(--accent-400), var(--shadow); }
    .ellipsis { white-space: nowrap; overflow: hidden; text-overflow: ellipsis; }
    .actions { margin-top: 4px; flex-wrap: wrap; }
    .slot { color: var(--purple); font-weight: 600; }
    .rider { color: var(--brand-700); font-weight: 600; }
  `,
})
export class StoreDeskPage implements OnInit {
  private api = inject(ApiService);
  private toast = inject(ToastService);
  private destroyRef = inject(DestroyRef);
  protected auth = inject(AuthService);
  protected rt = inject(RealtimeService);

  protected columns = COLUMNS;
  protected isAdmin = this.auth.hasRole('Admin');
  protected stores = signal<Store[]>([]);
  protected storeId = signal<string | null>(null);
  protected orders = signal<OrderSummary[]>([]);
  protected busy = signal<string | null>(null);
  protected fresh = signal(new Set<string>());
  private now = signal(Date.now());

  protected byStatus = computed(() => {
    const map: Partial<Record<OrderStatus, OrderSummary[]>> = {};
    for (const o of this.orders()) (map[o.status] ??= []).push(o);
    return map;
  });

  async ngOnInit() {
    if (this.isAdmin) {
      const stores = await this.api.stores();
      this.stores.set(stores);
      this.storeId.set(this.auth.user()?.store?.id ?? stores[0]?.id ?? null);
    }
    await this.load();

    // Live: refetch when anything changes in this store; chime on brand-new orders.
    this.rt.orderUpdated$.pipe(
      filter(e => !this.storeId() || e.storeId === this.storeId() || !this.isAdmin),
      takeUntilDestroyed(this.destroyRef),
    ).subscribe(e => {
      if (e.status === 'Placed') {
        this.chime();
        this.toast.info(`New order #${e.orderNumber}`);
        this.fresh.update(s => new Set(s).add(e.orderId));
        setTimeout(() => this.fresh.update(s => { const n = new Set(s); n.delete(e.orderId); return n; }), 8000);
      }
    });
    this.rt.orderUpdated$.pipe(debounceTime(250), takeUntilDestroyed(this.destroyRef)).subscribe(() => this.load());

    const timer = setInterval(() => this.now.set(Date.now()), 30_000);
    this.destroyRef.onDestroy(() => clearInterval(timer));
  }

  async load() {
    const res = await this.api.storeQueue({ status: 'active', storeId: this.isAdmin ? this.storeId() : null, pageSize: 100 });
    this.orders.set(res.items);
  }

  async act(o: OrderSummary, action: 'accept' | 'start-packing' | 'ready') {
    this.busy.set(o.id);
    try { await this.api.storeAction(o.id, action); await this.load(); } catch { /* toast */ } finally { this.busy.set(null); }
  }

  async reject(o: OrderSummary) {
    const reason = prompt(`Reject #${o.orderNumber}? Tell the customer why:`, 'Items out of stock');
    if (reason === null) return;
    this.busy.set(o.id);
    try { await this.api.storeAction(o.id, 'reject', reason); await this.load(); } catch { /* toast */ } finally { this.busy.set(null); }
  }

  protected ago(iso: string) {
    const mins = Math.floor((this.now() - new Date(iso).getTime()) / 60000);
    return mins < 1 ? 'just now' : mins < 60 ? `${mins} min ago` : `${Math.floor(mins / 60)} h ${mins % 60} min ago`;
  }

  private chime() {
    try {
      const ctx = new AudioContext();
      const osc = ctx.createOscillator();
      const gain = ctx.createGain();
      osc.frequency.value = 880;
      gain.gain.setValueAtTime(0.15, ctx.currentTime);
      gain.gain.exponentialRampToValueAtTime(0.001, ctx.currentTime + 0.6);
      osc.connect(gain).connect(ctx.destination);
      osc.start();
      osc.stop(ctx.currentTime + 0.6);
    } catch { /* audio not allowed until the user interacts with the page */ }
  }
}
