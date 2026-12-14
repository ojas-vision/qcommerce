import { Component, OnInit, inject, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { ApiService } from '../core/api.service';
import { Category } from '../core/models';
import { ToastService } from '../core/toast.service';
import { ModalComponent } from '../shared/ui';

@Component({
  selector: 'nb-categories',
  imports: [FormsModule, ModalComponent],
  template: `
    <div class="page">
      <div class="page-head"><h1>Categories</h1><button class="btn btn-primary" (click)="draft.set({ name: '', icon: '🥟', color: '#FFE8D6', sortOrder: items().length, isActive: true })">+ New category</button></div>
      <div class="tiles">
        @for (c of items(); track c.id) {
          <button class="card tile" [class.inactive]="!c.isActive" (click)="draft.set({ ...c })">
            <span class="ico" [style.background]="c.color">{{ c.icon || '🛒' }}</span>
            <b>{{ c.name }}</b><span class="small muted">#{{ c.sortOrder }} · {{ c.isActive ? 'Visible' : 'Hidden' }}</span>
          </button>
        }
      </div>
    </div>
    @if (draft(); as d) {
      <nb-modal [title]="d.id ? 'Edit category' : 'New category'" (close)="draft.set(null)">
        <label class="field">Name <input [(ngModel)]="d.name" /></label>
        <div class="row">
          <label class="field">Icon (emoji) <input [(ngModel)]="d.icon" maxlength="4" /></label>
          <label class="field">Tile colour <input type="color" [(ngModel)]="d.color" /></label>
          <label class="field">Order <input type="number" [(ngModel)]="d.sortOrder" /></label>
        </div>
        <label class="check"><input type="checkbox" [(ngModel)]="d.isActive" /> Visible in the app</label>
        <ng-container footer>
          @if (d.id) { <button class="btn btn-danger" (click)="remove(d)">Delete</button><span class="spacer"></span> }
          <button class="btn" (click)="draft.set(null)">Cancel</button>
          <button class="btn btn-primary" (click)="save(d)">Save</button>
        </ng-container>
      </nb-modal>
    }
  `,
  styles: `
    .tiles { display: grid; grid-template-columns: repeat(auto-fill, minmax(180px, 1fr)); gap: 12px; }
    .tile { display: grid; justify-items: start; gap: 6px; padding: 16px; text-align: left; cursor: pointer; font: inherit; }
    .tile:hover { border-color: var(--brand-600); }
    .tile.inactive { opacity: .55; }
    .ico { width: 48px; height: 48px; border-radius: 12px; display: grid; place-items: center; font-size: 26px; }
  `,
})
export class CategoriesPage implements OnInit {
  private api = inject(ApiService);
  private toast = inject(ToastService);
  protected items = signal<Category[]>([]);
  protected draft = signal<Partial<Category> | null>(null);

  async ngOnInit() { this.items.set(await this.api.categories()); }

  async save(d: Partial<Category>) {
    try {
      await this.api.saveCategory({ ...d, color: d.color?.toUpperCase() });
      this.toast.success('Category saved');
      this.draft.set(null);
      this.items.set(await this.api.categories());
    } catch { /* toast */ }
  }

  async remove(d: Partial<Category>) {
    if (!d.id || !confirm(`Delete the category "${d.name}"?`)) return;
    try {
      const r = await this.api.deleteCategory(d.id);
      this.toast.success(r.message);
      this.draft.set(null);
      this.items.set(await this.api.categories());
    } catch { /* toast shows why, e.g. it still has products */ }
  }
}
