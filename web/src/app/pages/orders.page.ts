import { CurrencyPipe, DatePipe } from '@angular/common';
import { Component, DestroyRef, OnInit, inject, signal } from '@angular/core';
import { takeUntilDestroyed } from '@angular/core/rxjs-interop';
import { FormsModule } from '@angular/forms';
import { Router } from '@angular/router';
import { debounceTime } from 'rxjs';
import { ApiService } from '../core/api.service';
import { OrderStatus, OrderSummary, Paged, STATUS_LABEL, Store } from '../core/models';
import { RealtimeService } from '../core/realtime.service';
import { PagerComponent, StatusBadgeComponent } from '../shared/ui';

@Component({
  selector: 'nb-orders',
  imports: [CurrencyPipe, DatePipe, FormsModule, PagerComponent, StatusBadgeComponent],
  template: `
    <div class="page">
      <div class="page-head"><h1>All orders</h1></div>
      <div class="card">
        <div class="row card-pad filters">
          <input placeholder="Order #, phone or name" [ngModel]="search()" (ngModelChange)="search.set($event); load(1)" />
          <select [ngModel]="status()" (ngModelChange)="status.set($event); load(1)" aria-label="Status">
            <option value="">All statuses</option>
            <option value="active">Active (not finished)</option>
            @for (s of statuses; track s) { <option [value]="s">{{ label(s) }}</option> }
          </select>
          <select [ngModel]="storeId()" (ngModelChange)="storeId.set($event); load(1)" aria-label="Store">
            <option value="">All stores</option>
            @for (s of stores(); track s.id) { <option [value]="s.id">{{ s.name }}</option> }
          </select>
        </div>
        <div class="table-wrap"><table class="table">
          <thead><tr><th>Order</th><th>Status</th><th>Customer</th><th>Store</th><th>Rider</th><th>Items</th><th>Total</th><th>Payment</th><th>Placed</th></tr></thead>
          <tbody>
            @for (o of page()?.items ?? []; track o.id) {
              <tr class="clickable" (click)="router.navigate(['/orders', o.id])">
                <td class="mono">#{{ o.orderNumber }}</td><td><nb-status [status]="o.status" /></td>
                <td>{{ o.customerName || '—' }}</td><td>{{ o.storeName }}</td><td>{{ o.riderName || '—' }}</td>
                <td class="num">{{ o.itemCount }}</td><td class="num">{{ o.total | currency:'INR':'symbol':'1.0-2' }}</td>
                <td class="small">{{ o.paymentMethod === 'CashOnDelivery' ? 'Cash' : 'Online' }} · {{ o.paymentStatus }}</td>
                <td class="small muted">{{ o.createdAt | date:'d MMM, h:mm a' }}</td>
              </tr>
            } @empty { <tr><td colspan="9" class="empty">No orders match.</td></tr> }
          </tbody>
        </table></div>
        @if (page(); as p) { <nb-pager [page]="p.page" [totalPages]="p.totalPages" [total]="p.total" (pageChange)="load($event)" /> }
      </div>
    </div>
  `,
  styles: `.filters { flex-wrap: wrap; } .filters input { width: 240px; }`,
})
export class OrdersPage implements OnInit {
  private api = inject(ApiService);
  private rt = inject(RealtimeService);
  private destroyRef = inject(DestroyRef);
  protected router = inject(Router);
  protected statuses: OrderStatus[] = ['PendingPayment', 'Placed', 'Accepted', 'Packing', 'ReadyForPickup', 'OutForDelivery', 'Delivered', 'Cancelled', 'Rejected'];
  protected page = signal<Paged<OrderSummary> | null>(null);
  protected stores = signal<Store[]>([]);
  protected search = signal('');
  protected status = signal('');
  protected storeId = signal('');
  private current = 1;

  async ngOnInit() {
    this.stores.set(await this.api.stores());
    await this.load(1);
    this.rt.orderUpdated$.pipe(debounceTime(500), takeUntilDestroyed(this.destroyRef)).subscribe(() => this.load());
  }

  async load(page = this.current) {
    this.current = page;
    this.page.set(await this.api.adminOrders({ search: this.search(), status: this.status(), storeId: this.storeId(), page, pageSize: 20 }));
  }

  label(s: OrderStatus) { return STATUS_LABEL[s]; }
}
