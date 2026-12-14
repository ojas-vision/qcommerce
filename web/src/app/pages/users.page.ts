import { DatePipe } from '@angular/common';
import { Component, OnInit, inject, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { ApiService } from '../core/api.service';
import { AuthService } from '../core/auth.service';
import { ALL_ROLES, Paged, Role, Store, User } from '../core/models';
import { ToastService } from '../core/toast.service';
import { ModalComponent, PagerComponent } from '../shared/ui';

interface Draft { id?: string; phone: string; name: string; roles: Set<Role>; storeId: string; }

const ROLE_HELP: Record<Role, string> = {
  Customer: 'Shops in the mobile app',
  Rider: 'Delivers orders in the mobile app (limited to a store if one is set)',
  StoreStaff: 'Runs the order desk and inventory of one store',
  Admin: 'Full access to this console',
};

/** Users & roles: an admin grants or removes roles. One person can hold several roles. */
@Component({
  selector: 'nb-users',
  imports: [DatePipe, FormsModule, ModalComponent, PagerComponent],
  template: `
    <div class="page">
      <div class="page-head"><h1>Users &amp; roles</h1><button class="btn btn-primary" (click)="openNew()">+ Add staff or rider</button></div>
      <div class="card">
        <div class="row card-pad">
          <input placeholder="Search name or phone" [ngModel]="search()" (ngModelChange)="search.set($event); load(1)" />
          <select [ngModel]="role()" (ngModelChange)="role.set($event); load(1)" aria-label="Role">
            <option value="">All roles</option>
            @for (r of roles; track r) { <option [value]="r">{{ r }}</option> }
          </select>
        </div>
        <div class="table-wrap"><table class="table">
          <thead><tr><th>Name</th><th>Phone</th><th>Roles</th><th>Store</th><th>Status</th><th>Joined</th><th></th></tr></thead>
          <tbody>
            @for (u of page()?.items ?? []; track u.id) {
              <tr [class.inactive]="!u.isActive">
                <td><b>{{ u.name || '—' }}</b></td><td class="mono">{{ u.phone }}</td>
                <td>@for (r of u.roles; track r) { <span class="role-chip" [class]="'role-chip ' + r">{{ r }}</span> }</td>
                <td>{{ u.store?.name || '—' }}</td>
                <td>{{ u.isActive ? 'Active' : 'Disabled' }}</td>
                <td class="small muted">{{ u.createdAt | date:'d MMM y' }}</td>
                <td class="row">
                  <button class="btn btn-sm" (click)="openEdit(u)">Edit roles</button>
                  @if (u.id !== me) { <button class="btn btn-sm" [class.btn-danger]="u.isActive" (click)="toggleActive(u)">{{ u.isActive ? 'Disable' : 'Enable' }}</button> }
                </td>
              </tr>
            } @empty { <tr><td colspan="7" class="empty">No users match.</td></tr> }
          </tbody>
        </table></div>
        @if (page(); as p) { <nb-pager [page]="p.page" [totalPages]="p.totalPages" [total]="p.total" (pageChange)="load($event)" /> }
      </div>
    </div>

    @if (draft(); as d) {
      <nb-modal [title]="d.id ? 'Edit roles' : 'Add a user'" (close)="draft.set(null)">
        @if (!d.id) {
          <label class="field">Mobile number <input [(ngModel)]="d.phone" placeholder="10-digit number" inputmode="numeric" /></label>
          <label class="field">Name <input [(ngModel)]="d.name" /></label>
          <p class="small muted">They sign in with an OTP on this number. No password needed.</p>
        } @else { <p><b>{{ d.name || d.phone }}</b>&nbsp; <span class="muted mono">{{ d.phone }}</span></p> }
        <div class="grid roles">
          @for (r of roles; track r) {
            <label class="check role-opt"><input type="checkbox" [checked]="d.roles.has(r)" (change)="toggle(d, r)" />
              <span><b>{{ r }}</b><br /><span class="small muted">{{ help[r] }}</span></span></label>
          }
        </div>
        @if (d.roles.has('StoreStaff') || d.roles.has('Rider')) {
          <label class="field">Store {{ d.roles.has('StoreStaff') ? '(required for store staff)' : '(optional for riders)' }}
            <select [(ngModel)]="d.storeId"><option value="">— none —</option>@for (s of stores(); track s.id) { <option [value]="s.id">{{ s.name }}</option> }</select>
          </label>
        }
        <p class="small muted">Role changes reach the user's app at their next token refresh (within 30 minutes) or when they sign in again.</p>
        <ng-container footer>
          <button class="btn" (click)="draft.set(null)">Cancel</button>
          <button class="btn btn-primary" [disabled]="saving() || d.roles.size === 0" (click)="save(d)">Save</button>
        </ng-container>
      </nb-modal>
    }
  `,
  styles: `
    tr.inactive td { opacity: .55; }
    .role-opt { align-items: flex-start; padding: 8px 10px; border: 1px solid var(--line); border-radius: 10px; }
    .role-opt input { margin-top: 3px; }
  `,
})
export class UsersPage implements OnInit {
  private api = inject(ApiService);
  private toast = inject(ToastService);
  protected me = inject(AuthService).user()?.id;
  protected roles = ALL_ROLES;
  protected help = ROLE_HELP;
  protected page = signal<Paged<User> | null>(null);
  protected stores = signal<Store[]>([]);
  protected search = signal('');
  protected role = signal('');
  protected draft = signal<Draft | null>(null);
  protected saving = signal(false);
  private current = 1;

  async ngOnInit() {
    this.stores.set(await this.api.stores());
    await this.load(1);
  }

  async load(page = this.current) {
    this.current = page;
    this.page.set(await this.api.users({ search: this.search(), role: this.role(), page, pageSize: 20 }));
  }

  openNew() { this.draft.set({ phone: '', name: '', roles: new Set<Role>(['Rider']), storeId: this.stores()[0]?.id ?? '' }); }
  openEdit(u: User) { this.draft.set({ id: u.id, phone: u.phone, name: u.name ?? '', roles: new Set(u.roles), storeId: u.store?.id ?? '' }); }

  toggle(d: Draft, r: Role) {
    const roles = new Set(d.roles);
    roles.has(r) ? roles.delete(r) : roles.add(r);
    this.draft.set({ ...d, roles });
  }

  async save(d: Draft) {
    this.saving.set(true);
    const roles = [...d.roles];
    const storeId = d.storeId || null;
    try {
      if (d.id) await this.api.setRoles(d.id, roles, storeId);
      else await this.api.createUser({ phone: d.phone, name: d.name || undefined, roles, storeId });
      this.toast.success('Saved');
      this.draft.set(null);
      await this.load();
    } catch { /* toast */ } finally { this.saving.set(false); }
  }

  async toggleActive(u: User) {
    if (u.isActive && !confirm(`Disable ${u.name || u.phone}? They will be signed out everywhere.`)) return;
    try { await this.api.setActive(u.id, !u.isActive); await this.load(); } catch { /* toast */ }
  }
}
