import { Component, OnInit, inject, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { ApiService } from '../core/api.service';
import { Store } from '../core/models';
import { ToastService } from '../core/toast.service';
import { ModalComponent } from '../shared/ui';

/** Dark stores. A customer is served by the nearest open store whose radius covers their address. */
@Component({
  selector: 'nb-stores',
  imports: [FormsModule, ModalComponent],
  template: `
    <div class="page">
      <div class="page-head"><h1>Dark stores</h1><button class="btn btn-primary" (click)="draft.set({ name: '', address: '', latitude: 12.97, longitude: 77.59, serviceRadiusKm: 4, isOpen: true })">+ New store</button></div>
      <div class="card"><div class="table-wrap"><table class="table">
        <thead><tr><th>Store</th><th>Address</th><th>Location</th><th>Radius</th><th>Status</th><th></th></tr></thead>
        <tbody>
          @for (s of items(); track s.id) {
            <tr>
              <td><b>{{ s.name }}</b></td><td>{{ s.address }}</td>
              <td class="mono small"><a [href]="'https://www.openstreetmap.org/?mlat=' + s.latitude + '&mlon=' + s.longitude + '#map=15/' + s.latitude + '/' + s.longitude" target="_blank" rel="noopener">{{ s.latitude }}, {{ s.longitude }} ↗</a></td>
              <td>{{ s.serviceRadiusKm }} km</td>
              <td>{{ s.isOpen ? '🟢 Open' : '⚪ Closed' }}</td>
              <td><button class="btn btn-sm" (click)="draft.set({ ...s })">Edit</button></td>
            </tr>
          }
        </tbody>
      </table></div></div>
    </div>
    @if (draft(); as d) {
      <nb-modal [title]="d.id ? 'Edit store' : 'New store'" (close)="draft.set(null)">
        <label class="field">Name <input [(ngModel)]="d.name" /></label>
        <label class="field">Address <input [(ngModel)]="d.address" /></label>
        <div class="row">
          <label class="field">Latitude <input type="number" step="0.0001" [(ngModel)]="d.latitude" /></label>
          <label class="field">Longitude <input type="number" step="0.0001" [(ngModel)]="d.longitude" /></label>
          <label class="field">Radius (km) <input type="number" step="0.5" min="0.5" [(ngModel)]="d.serviceRadiusKm" /></label>
        </div>
        <label class="check"><input type="checkbox" [(ngModel)]="d.isOpen" /> Open and taking orders</label>
        <ng-container footer>
          <button class="btn" (click)="draft.set(null)">Cancel</button>
          <button class="btn btn-primary" (click)="save(d)">Save</button>
        </ng-container>
      </nb-modal>
    }
  `,
})
export class StoresPage implements OnInit {
  private api = inject(ApiService);
  private toast = inject(ToastService);
  protected items = signal<Store[]>([]);
  protected draft = signal<Partial<Store> | null>(null);

  async ngOnInit() { this.items.set(await this.api.stores()); }

  async save(d: Partial<Store>) {
    try {
      await this.api.saveStore(d);
      this.toast.success('Store saved');
      this.draft.set(null);
      this.items.set(await this.api.stores());
    } catch { /* toast */ }
  }
}
