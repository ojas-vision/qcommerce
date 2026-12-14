import { CurrencyPipe, DatePipe } from '@angular/common';
import { Component, DestroyRef, OnInit, computed, inject, signal } from '@angular/core';
import { takeUntilDestroyed } from '@angular/core/rxjs-interop';
import { Router, RouterLink } from '@angular/router';
import { debounceTime } from 'rxjs';
import { ApiService } from '../core/api.service';
import { Dashboard, OrderStatus, STATUS_LABEL } from '../core/models';
import { RealtimeService } from '../core/realtime.service';
import { StatusBadgeComponent } from '../shared/ui';

/** Admin overview. Refreshes itself whenever any order changes anywhere. */
@Component({
  selector: 'nb-dashboard',
  imports: [CurrencyPipe, DatePipe, RouterLink, StatusBadgeComponent],
  template: `
    <div class="page">
      <div class="page-head">
        <h1>Dashboard</h1>
        <span class="row small muted"><span class="live-dot" [class.on]="rt.connected()"></span>{{ rt.connected() ? 'Live' : 'Offline' }}</span>
      </div>

      @if (data(); as d) {
        <div class="kpis">
          <div class="card card-pad kpi"><span class="muted small">Orders today</span><b>{{ d.ordersToday }}</b></div>
          <div class="card card-pad kpi"><span class="muted small">Delivered revenue today</span><b>{{ d.revenueToday | currency:'INR':'symbol':'1.0-0' }}</b></div>
          <div class="card card-pad kpi"><span class="muted small">Active orders</span><b>{{ d.activeOrders }}</b></div>
          <div class="card card-pad kpi"><span class="muted small">Avg. order-to-door today</span><b>{{ d.avgDeliveryMinutesToday !== null ? d.avgDeliveryMinutesToday + ' min' : '—' }}</b></div>
          <div class="card card-pad kpi"><span class="muted small">Riders online</span><b>{{ d.ridersOnline }} <small class="muted">/ {{ d.riders }}</small></b></div>
          <div class="card card-pad kpi"><span class="muted small">Low-stock items</span><b [class.warn]="d.lowStockItems > 0">{{ d.lowStockItems }}</b><a routerLink="/inventory" class="small">Open inventory</a></div>
        </div>

        <div class="two">
          <section class="card card-pad">
            <h2>Orders, last 7 days</h2>
            <div class="chart">
              @for (p of d.last7Days; track p.date) {
                <div class="bar-col" [title]="p.orders + ' orders, ' + (p.revenue | currency:'INR':'symbol':'1.0-0') + ' delivered'">
                  <span class="val num">{{ p.orders }}</span>
                  <div class="bar" [style.height.%]="maxOrders() ? (p.orders / maxOrders()) * 100 : 0"></div>
                  <span class="small muted">{{ p.date | date:'EEE' }}</span>
                </div>
              }
            </div>
          </section>

          <section class="card card-pad">
            <h2>Active right now</h2>
            <div class="pipeline">
              @for (s of pipeline; track s) {
                <div class="stage"><span class="num big">{{ d.activeByStatus[s] ?? 0 }}</span><span class="small muted">{{ label(s) }}</span></div>
              }
            </div>
            <div class="people small muted">{{ d.customers }} customers · {{ d.riders }} riders · {{ d.storeStaff }} store staff · {{ d.stores }} stores · {{ d.products }} products</div>
          </section>
        </div>

        <section class="card">
          <div class="card-pad row"><h2>Latest orders</h2><span class="spacer"></span><a routerLink="/orders">See all</a></div>
          <div class="table-wrap"><table class="table">
            <thead><tr><th>Order</th><th>Status</th><th>Customer</th><th>Store</th><th>Rider</th><th>Total</th><th>Placed</th></tr></thead>
            <tbody>
              @for (o of d.recentOrders; track o.id) {
                <tr class="clickable" (click)="open(o.id)">
                  <td class="mono">#{{ o.orderNumber }}</td><td><nb-status [status]="o.status" /></td>
                  <td>{{ o.customerName || '—' }}</td><td>{{ o.storeName }}</td><td>{{ o.riderName || '—' }}</td>
                  <td class="num">{{ o.total | currency:'INR':'symbol':'1.0-2' }}</td><td class="small muted">{{ o.createdAt | date:'d MMM, h:mm a' }}</td>
                </tr>
              } @empty { <tr><td colspan="7" class="empty">No orders yet. Place one from the mobile app.</td></tr> }
            </tbody>
          </table></div>
        </section>
      } @else { <div class="empty">Loading…</div> }
    </div>
  `,
  styles: `
    .kpis { display: grid; grid-template-columns: repeat(auto-fill, minmax(190px, 1fr)); gap: 12px; margin-bottom: 14px; }
    .kpi { display: grid; gap: 4px; }
    .kpi b { font-size: 26px; font-variant-numeric: tabular-nums; letter-spacing: -.5px; }
    .kpi b small { font-size: 14px; }
    .warn { color: var(--amber); }
    .two { display: grid; grid-template-columns: 1.2fr 1fr; gap: 14px; margin-bottom: 14px; }
    .chart { display: flex; align-items: flex-end; gap: 10px; height: 180px; padding-top: 16px; }
    .bar-col { flex: 1; display: flex; flex-direction: column; align-items: center; justify-content: flex-end; gap: 4px; height: 100%; }
    .bar { width: 100%; max-width: 42px; min-height: 2px; border-radius: 6px 6px 2px 2px; background: linear-gradient(var(--brand-600), var(--brand-700)); }
    .val { font-size: 12px; font-weight: 700; }
    .pipeline { display: grid; grid-template-columns: repeat(5, 1fr); gap: 8px; margin: 16px 0; }
    .stage { display: grid; justify-items: center; text-align: center; gap: 2px; background: var(--bg); border-radius: 10px; padding: 12px 4px; }
    .big { font-size: 24px; font-weight: 800; }
    @media (max-width: 1000px) { .two { grid-template-columns: 1fr; } }
  `,
})
export class DashboardPage implements OnInit {
  private api = inject(ApiService);
  private router = inject(Router);
  private destroyRef = inject(DestroyRef);
  protected rt = inject(RealtimeService);
  protected data = signal<Dashboard | null>(null);
  protected maxOrders = computed(() => Math.max(0, ...(this.data()?.last7Days.map(d => d.orders) ?? [0])));
  protected pipeline: OrderStatus[] = ['Placed', 'Accepted', 'Packing', 'ReadyForPickup', 'OutForDelivery'];

  async ngOnInit() {
    await this.load();
    this.rt.orderUpdated$.pipe(debounceTime(500), takeUntilDestroyed(this.destroyRef)).subscribe(() => this.load());
  }

  async load() { this.data.set(await this.api.dashboard()); }
  open(id: string) { this.router.navigate(['/orders', id]); }
  label(s: OrderStatus) { return STATUS_LABEL[s]; }
}
