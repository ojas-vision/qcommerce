import { CurrencyPipe } from '@angular/common';
import { Component, OnInit, inject, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { ApiService } from '../core/api.service';
import { Category, Paged, Product } from '../core/models';
import { ToastService } from '../core/toast.service';
import { ModalComponent, PagerComponent } from '../shared/ui';

@Component({
  selector: 'nb-products',
  imports: [CurrencyPipe, FormsModule, ModalComponent, PagerComponent],
  template: `
    <div class="page">
      <div class="page-head"><h1>Products</h1><button class="btn btn-primary" (click)="openNew()">+ New product</button></div>
      <div class="card">
        <div class="row card-pad">
          <input placeholder="Search products" [ngModel]="search()" (ngModelChange)="search.set($event); load(1)" />
          <select [ngModel]="categoryId()" (ngModelChange)="categoryId.set($event); load(1)" aria-label="Category">
            <option value="">All categories</option>
            @for (c of categories(); track c.id) { <option [value]="c.id">{{ c.name }}</option> }
          </select>
        </div>
        <div class="table-wrap"><table class="table">
          <thead><tr><th>Product</th><th>Category</th><th>MRP</th><th>Price</th><th>Discount</th><th>Status</th><th></th></tr></thead>
          <tbody>
            @for (p of page()?.items ?? []; track p.id) {
              <tr [class.inactive]="!p.isActive">
                <td><div class="row"><span class="icon-tile">{{ p.icon || '🛒' }}</span><div><b>{{ p.name }}</b><div class="small muted">{{ p.unit }}</div></div></div></td>
                <td>{{ p.categoryName }}</td>
                <td class="num muted">{{ p.mrp | currency:'INR':'symbol':'1.0-2' }}</td>
                <td class="num"><b>{{ p.price | currency:'INR':'symbol':'1.0-2' }}</b></td>
                <td>{{ p.discountPercent ? p.discountPercent + '% off' : '—' }}</td>
                <td>{{ p.isActive ? 'On sale' : 'Hidden' }}</td>
                <td><button class="btn btn-sm" (click)="openEdit(p)">Edit</button></td>
              </tr>
            } @empty { <tr><td colspan="7" class="empty">No products match.</td></tr> }
          </tbody>
        </table></div>
        @if (page(); as pg) { <nb-pager [page]="pg.page" [totalPages]="pg.totalPages" [total]="pg.total" (pageChange)="load($event)" /> }
      </div>
    </div>

    @if (draft(); as d) {
      <nb-modal [title]="d.id ? 'Edit product' : 'New product'" (close)="draft.set(null)">
        <label class="field">Name <input [(ngModel)]="d.name" /></label>
        <div class="two">
          <label class="field">Category <select [(ngModel)]="d.categoryId">@for (c of categories(); track c.id) { <option [value]="c.id">{{ c.name }}</option> }</select></label>
          <label class="field">Pack size <input [(ngModel)]="d.unit" placeholder="500 g, 1 L, 6 pcs" /></label>
          <label class="field">MRP (₹) <input type="number" min="0" step="0.5" [(ngModel)]="d.mrp" /></label>
          <label class="field">Selling price (₹) <input type="number" min="0" step="0.5" [(ngModel)]="d.price" /></label>
          <label class="field">Icon (emoji) <input [(ngModel)]="d.icon" maxlength="4" /></label>
          <label class="field">Image URL (optional) <input [(ngModel)]="d.imageUrl" placeholder="https://…" /></label>
        </div>
        <label class="field">Description <textarea rows="3" [(ngModel)]="d.description"></textarea></label>
        <label class="check"><input type="checkbox" [(ngModel)]="d.isActive" /> On sale (visible to customers)</label>
        @if (!d.id) {
          <label class="field">Starting stock in every store <input type="number" min="0" step="1" [(ngModel)]="initialStock" /></label>
          <p class="small muted">You can change each store's stock later under Stock.</p>
        }
        <ng-container footer>
          @if (d.id) { <button class="btn btn-danger" [disabled]="saving()" (click)="remove(d)">Delete</button><span class="spacer"></span> }
          <button class="btn" (click)="draft.set(null)">Cancel</button>
          <button class="btn btn-primary" [disabled]="saving()" (click)="save(d)">Save</button>
        </ng-container>
      </nb-modal>
    }
  `,
  styles: `.two { display: grid; grid-template-columns: 1fr 1fr; gap: 12px; } tr.inactive td { opacity: .55; }`,
})
export class ProductsPage implements OnInit {
  private api = inject(ApiService);
  private toast = inject(ToastService);
  protected page = signal<Paged<Product> | null>(null);
  protected categories = signal<Category[]>([]);
  protected search = signal('');
  protected categoryId = signal('');
  protected draft = signal<Partial<Product> | null>(null);
  protected saving = signal(false);
  protected initialStock = 25;
  private current = 1;

  async ngOnInit() {
    this.categories.set(await this.api.categories());
    await this.load(1);
  }

  async load(page = this.current) {
    this.current = page;
    this.page.set(await this.api.products({ search: this.search(), categoryId: this.categoryId(), page, pageSize: 20 }));
  }

  openNew() { this.initialStock = 25; this.draft.set({ name: '', unit: '', mrp: 0, price: 0, icon: '🥟', isActive: true, categoryId: this.categories()[0]?.id }); }
  openEdit(p: Product) { this.draft.set({ ...p }); }

  async save(d: Partial<Product>) {
    this.saving.set(true);
    try {
      await this.api.saveProduct({ ...d, imageUrl: d.imageUrl || null, description: d.description || null, ...(d.id ? {} : { initialStock: this.initialStock }) } as Partial<Product>);
      this.toast.success('Product saved');
      this.draft.set(null);
      await this.load();
    } catch { /* toast */ } finally { this.saving.set(false); }
  }

  async remove(d: Partial<Product>) {
    if (!d.id || !confirm(`Delete "${d.name}"? This cannot be undone.`)) return;
    this.saving.set(true);
    try {
      const r = await this.api.deleteProduct(d.id);
      this.toast.success(r.message);
      this.draft.set(null);
      await this.load();
    } catch { /* toast */ } finally { this.saving.set(false); }
  }
}
