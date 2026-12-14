import { CurrencyPipe, DatePipe } from '@angular/common';
import { Component, OnInit, inject, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { ApiService } from '../core/api.service';
import { AuthService } from '../core/auth.service';
import { InventoryRow, Paged, Store } from '../core/models';
import { ToastService } from '../core/toast.service';
import { PagerComponent } from '../shared/ui';

/** Stock per product for one dark store. Staff edit their own store; admins pick any store. */
@Component({
  selector: 'nb-inventory',
  imports: [FormsModule, CurrencyPipe, DatePipe, PagerComponent],
  template: `
    <div class="page">
      <div class="page-head">
        <h1>Inventory</h1>
        @if (isAdmin) {
          <select [ngModel]="storeId()" (ngModelChange)="storeId.set($event); load(1)" aria-label="Store">
            @for (s of stores(); track s.id) { <option [value]="s.id">{{ s.name }}</option> }
          </select>
        } @else { <span class="muted">🏬 {{ auth.user()?.store?.name }}</span> }
      </div>

      <div class="card">
        <div class="row card-pad">
          <input placeholder="Search products…" [ngModel]="search()" (ngModelChange)="search.set($event); load(1)" />
          <label class="check"><input type="checkbox" [ngModel]="lowOnly()" (ngModelChange)="lowOnly.set($event); load(1)" /> Low stock only (≤ 5)</label>
        </div>
        <div class="table-wrap">
          <table class="table">
            <thead><tr><th>Product</th><th>Category</th><th>Price</th><th>In stock</th><th>Quick adjust</th><th>Set exact</th><th>Updated</th></tr></thead>
            <tbody>
              @for (r of page()?.items ?? []; track r.productId) {
                <tr>
                  <td><div class="row"><span class="icon-tile">{{ r.icon || '🛒' }}</span><div><b>{{ r.productName }}</b><div class="small muted">{{ r.unit }}</div></div></div></td>
                  <td class="muted">{{ r.categoryName }}</td>
                  <td class="num">{{ r.price | currency:'INR':'symbol':'1.0-2' }}</td>
                  <td><span class="qty" [class.low]="r.quantity <= 5" [class.out]="r.quantity === 0">{{ r.quantity === 0 ? 'Out' : r.quantity }}</span></td>
                  <td><div class="row">
                    <button class="btn btn-sm" (click)="adjust(r, -1)" [disabled]="r.quantity === 0">−1</button>
                    <button class="btn btn-sm" (click)="adjust(r, 1)">+1</button>
                    <button class="btn btn-sm" (click)="adjust(r, 12)">+12</button>
                  </div></td>
                  <td><form class="row" (ngSubmit)="set(r, qty.value)"><input #qty type="number" min="0" class="qty-input" [value]="r.quantity" /><button class="btn btn-sm">Save</button></form></td>
                  <td class="small muted">{{ r.updatedAt ? (r.updatedAt | date:'d MMM, h:mm a') : '—' }}</td>
                </tr>
              } @empty { <tr><td colspan="7" class="empty">No products match.</td></tr> }
            </tbody>
          </table>
        </div>
        @if (page(); as p) { <nb-pager [page]="p.page" [totalPages]="p.totalPages" [total]="p.total" (pageChange)="load($event)" /> }
      </div>
    </div>
  `,
  styles: `
    .qty { font-weight: 700; font-variant-numeric: tabular-nums; }
    .qty.low { color: var(--amber); }
    .qty.out { color: var(--red); }
    .qty-input { width: 80px; }
  `,
})
export class InventoryPage implements OnInit {
  private api = inject(ApiService);
  private toast = inject(ToastService);
  protected auth = inject(AuthService);
  protected isAdmin = this.auth.hasRole('Admin');
  protected stores = signal<Store[]>([]);
  protected storeId = signal<string | null>(null);
  protected page = signal<Paged<InventoryRow> | null>(null);
  protected search = signal('');
  protected lowOnly = signal(false);
  private currentPage = 1;

  async ngOnInit() {
    if (this.isAdmin) {
      const stores = await this.api.stores();
      this.stores.set(stores);
      this.storeId.set(this.auth.user()?.store?.id ?? stores[0]?.id ?? null);
    }
    await this.load(1);
  }

  async load(page = this.currentPage) {
    this.currentPage = page;
    this.page.set(await this.api.inventory({
      storeId: this.isAdmin ? this.storeId() : null, search: this.search(), lowStockOnly: this.lowOnly(), page, pageSize: 25,
    }));
  }

  async adjust(r: InventoryRow, delta: number) {
    try { this.replace(await this.api.adjustStock(r.productId, delta, this.isAdmin ? this.storeId() : null)); } catch { /* toast */ }
  }

  async set(r: InventoryRow, value: string) {
    const qty = Number(value);
    if (!Number.isInteger(qty) || qty < 0) { this.toast.error('Enter a whole number, 0 or more.'); return; }
    try {
      this.replace(await this.api.setStock(r.productId, qty, this.isAdmin ? this.storeId() : null));
      this.toast.success(`${r.productName}: stock set to ${qty}`);
    } catch { /* toast */ }
  }

  private replace(row: InventoryRow) {
    this.page.update(p => p && { ...p, items: p.items.map(i => i.productId === row.productId ? row : i) });
  }
}
