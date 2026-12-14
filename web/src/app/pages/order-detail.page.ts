import { CurrencyPipe, DatePipe } from '@angular/common';
import { Component, DestroyRef, OnDestroy, OnInit, inject, input, signal } from '@angular/core';
import { takeUntilDestroyed } from '@angular/core/rxjs-interop';
import { RouterLink } from '@angular/router';
import { filter } from 'rxjs';
import { ApiService } from '../core/api.service';
import { AuthService } from '../core/auth.service';
import { Order, STATUS_LABEL } from '../core/models';
import { RealtimeService } from '../core/realtime.service';
import { StatusBadgeComponent } from '../shared/ui';

/** One order with items, live status timeline and the rider's last known position. */
@Component({
  selector: 'nb-order-detail',
  imports: [CurrencyPipe, DatePipe, RouterLink, StatusBadgeComponent],
  template: `
    <div class="page">
      @if (order(); as o) {
        <div class="page-head">
          <h1>Order <span class="mono">#{{ o.orderNumber }}</span></h1>
          <nb-status [status]="o.status" />
          @if (isAdmin && !final(o)) { <button class="btn btn-danger btn-sm" (click)="cancel(o)">Cancel order</button> }
          <a class="btn btn-sm" [routerLink]="isAdmin ? '/orders' : '/store'">Back</a>
        </div>

        <div class="layout">
          <div class="grid">
            <section class="card">
              <div class="card-pad"><h2>Items ({{ o.itemCount }})</h2></div>
              <table class="table">
                @for (i of o.items; track i.productId) {
                  <tr><td><div class="row"><span class="icon-tile">{{ i.icon || '🛒' }}</span><div><b>{{ i.productName }}</b><div class="small muted">{{ i.unit }}</div></div></div></td>
                    <td class="num">{{ i.quantity }} × {{ i.unitPrice | currency:'INR':'symbol':'1.0-2' }}</td>
                    <td class="num right"><b>{{ i.lineTotal | currency:'INR':'symbol':'1.0-2' }}</b></td></tr>
                }
                <tr><td colspan="2" class="muted">Item total</td><td class="num right">{{ o.subtotal | currency:'INR':'symbol':'1.0-2' }}</td></tr>
                <tr><td colspan="2" class="muted">Delivery fee</td><td class="num right">{{ o.deliveryFee ? (o.deliveryFee | currency:'INR':'symbol':'1.0-2') : 'Free' }}</td></tr>
                <tr><td colspan="2" class="muted">Handling fee</td><td class="num right">{{ o.handlingFee | currency:'INR':'symbol':'1.0-2' }}</td></tr>
                <tr><td colspan="2"><b>Total</b> <span class="small muted">· {{ o.paymentMethod === 'CashOnDelivery' ? 'Cash on delivery' : 'Online' }} · {{ o.paymentStatus }}</span></td>
                  <td class="num right"><b>{{ o.total | currency:'INR':'symbol':'1.0-2' }}</b></td></tr>
              </table>
            </section>
          </div>

          <div class="grid">
            <section class="card card-pad grid">
              <h2>People</h2>
              <div><div class="small muted">Customer</div><b>{{ o.customer.name || '—' }}</b> · {{ o.customer.phone }}</div>
              <div><div class="small muted">Deliver to</div>{{ o.addressText }}
                @if (o.slotType === 'Scheduled') { <div class="small">⏰ {{ o.scheduledFor | date:'d MMM, h:mm a' }}</div> }</div>
              <div><div class="small muted">Store</div>{{ o.store.name }}</div>
              <div><div class="small muted">Rider</div>
                @if (o.rider) { <b>{{ o.rider.name }}</b> · {{ o.rider.phone }} } @else { <span class="muted">Not assigned yet</span> }</div>
              @if (o.riderLatitude && o.riderLongitude) {
                <div><div class="small muted">Rider location <span class="live-dot on"></span></div>
                  <a [href]="mapUrl(o.riderLatitude, o.riderLongitude)" target="_blank" rel="noopener">{{ o.riderLatitude.toFixed(5) }}, {{ o.riderLongitude.toFixed(5) }} ↗</a></div>
              }
              @if (o.deliveryCode) { <div><div class="small muted">Delivery code (customer shares at the door)</div><b class="mono">{{ o.deliveryCode }}</b></div> }
              @if (o.cancelReason) { <div><div class="small muted">Reason</div>{{ o.cancelReason }}</div> }
            </section>

            <section class="card card-pad">
              <h2>Timeline</h2>
              <ol class="timeline">
                @for (h of o.history; track $index) {
                  <li><b>{{ label(h.status) }}</b> @if (h.note) { <span class="muted">— {{ h.note }}</span> }<div class="small muted">{{ h.at | date:'d MMM, h:mm:ss a' }}</div></li>
                }
              </ol>
            </section>
          </div>
        </div>
      } @else { <div class="empty">Loading…</div> }
    </div>
  `,
  styles: `
    .layout { display: grid; grid-template-columns: 1.4fr 1fr; gap: 14px; align-items: start; }
    .right { text-align: right; }
    .timeline { list-style: none; padding: 0; margin: 10px 0 0; display: grid; gap: 12px; border-left: 2px solid var(--green-100); }
    .timeline li { padding-left: 14px; position: relative; }
    .timeline li::before { content: ""; position: absolute; left: -6px; top: 5px; width: 10px; height: 10px; border-radius: 50%; background: var(--green-700); }
    @media (max-width: 1000px) { .layout { grid-template-columns: 1fr; } }
  `,
})
export class OrderDetailPage implements OnInit, OnDestroy {
  readonly id = input.required<string>();
  private api = inject(ApiService);
  private rt = inject(RealtimeService);
  private destroyRef = inject(DestroyRef);
  protected isAdmin = inject(AuthService).hasRole('Admin');
  protected order = signal<Order | null>(null);

  async ngOnInit() {
    await this.load();
    await this.rt.joinOrder(this.id());
    this.rt.orderUpdated$.pipe(filter(e => e.orderId === this.id()), takeUntilDestroyed(this.destroyRef)).subscribe(() => this.load());
    this.rt.riderLocation$.pipe(filter(e => e.orderId === this.id()), takeUntilDestroyed(this.destroyRef))
      .subscribe(e => this.order.update(o => o && { ...o, riderLatitude: e.latitude, riderLongitude: e.longitude }));
  }

  ngOnDestroy() { this.rt.leaveOrder(this.id()); }

  async load() { this.order.set(await this.api.order(this.id())); }

  async cancel(o: Order) {
    const reason = prompt(`Cancel #${o.orderNumber}? Reason:`, 'Cancelled by support');
    if (reason === null) return;
    try { this.order.set(await this.api.adminCancel(o.id, reason)); } catch { /* toast */ }
  }

  protected final(o: Order) { return ['Delivered', 'Cancelled', 'Rejected', 'OutForDelivery'].includes(o.status); }
  protected label(s: Order['status']) { return STATUS_LABEL[s] ?? s; }
  protected mapUrl(lat: number, lng: number) { return `https://www.openstreetmap.org/?mlat=${lat}&mlon=${lng}#map=17/${lat}/${lng}`; }
}
