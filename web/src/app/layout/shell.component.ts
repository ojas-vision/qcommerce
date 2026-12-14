import { Component, OnDestroy, OnInit, computed, inject } from '@angular/core';
import { RouterLink, RouterLinkActive, RouterOutlet } from '@angular/router';
import { AuthService } from '../core/auth.service';
import { Role } from '../core/models';
import { RealtimeService } from '../core/realtime.service';
import { LogoComponent } from '../shared/ui';

interface NavItem { path: string; label: string; icon: string; roles: Role[]; }

/** One console for every staff role: the menu only shows what the signed-in user's roles allow. */
const NAV: NavItem[] = [
  { path: '/dashboard', label: 'Dashboard', icon: '📊', roles: ['Admin'] },
  { path: '/store', label: 'Order desk', icon: '🛎️', roles: ['StoreStaff', 'Admin'] },
  { path: '/inventory', label: 'Inventory', icon: '📦', roles: ['StoreStaff', 'Admin'] },
  { path: '/orders', label: 'All orders', icon: '🧾', roles: ['Admin'] },
  { path: '/users', label: 'Users & roles', icon: '👥', roles: ['Admin'] },
  { path: '/products', label: 'Products', icon: '🥕', roles: ['Admin'] },
  { path: '/categories', label: 'Categories', icon: '🗂️', roles: ['Admin'] },
  { path: '/stores', label: 'Dark stores', icon: '🏬', roles: ['Admin'] },
];

@Component({
  selector: 'nb-shell',
  imports: [RouterOutlet, RouterLink, RouterLinkActive, LogoComponent],
  template: `
    <aside class="side">
      <a class="brand" routerLink="/"><nb-logo [size]="34" /><span>Nimbu<small>console</small></span></a>
      <nav>
        @for (item of nav(); track item.path) {
          <a [routerLink]="item.path" routerLinkActive="active"><span class="ico">{{ item.icon }}</span>{{ item.label }}</a>
        }
      </nav>
      <div class="me">
        <div class="row"><span class="live-dot" [class.on]="rt.connected()" [title]="rt.connected() ? 'Live updates on' : 'Live updates off'"></span>
          <strong>{{ auth.user()?.name || auth.user()?.phone }}</strong></div>
        <div>@for (r of auth.roles(); track r) { <span class="role-chip" [class]="'role-chip ' + r">{{ r }}</span> }</div>
        @if (auth.user()?.store; as store) { <div class="small muted">🏬 {{ store.name }}</div> }
        <button class="btn btn-sm" (click)="auth.logout()">Sign out</button>
      </div>
    </aside>
    <main><router-outlet /></main>
  `,
  styles: `
    :host { display: grid; grid-template-columns: 232px 1fr; min-height: 100vh; }
    .side { background: var(--green-900); color: #DCEBE1; display: flex; flex-direction: column; padding: 18px 14px; position: sticky; top: 0; height: 100vh; }
    .brand { display: flex; align-items: center; gap: 10px; color: #fff; font-size: 19px; font-weight: 800; letter-spacing: -.3px; padding: 4px 8px 18px; text-decoration: none; }
    .brand small { display: block; font-size: 11px; font-weight: 500; color: var(--lime-400); letter-spacing: .5px; text-transform: uppercase; }
    nav { display: grid; gap: 2px; }
    nav a { display: flex; align-items: center; gap: 10px; padding: 9px 10px; border-radius: 9px; color: #DCEBE1; font-weight: 550; text-decoration: none; }
    nav a:hover { background: rgb(255 255 255 / 7%); }
    nav a.active { background: var(--lime-400); color: var(--ink); }
    .ico { width: 20px; text-align: center; }
    .me { margin-top: auto; display: grid; gap: 8px; padding: 12px 8px 0; border-top: 1px solid rgb(255 255 255 / 12%); }
    .me .btn { justify-self: start; }
    main { min-width: 0; }
    @media (max-width: 760px) {
      :host { grid-template-columns: 1fr; }
      .side { position: static; height: auto; }
      nav { grid-template-columns: repeat(auto-fill, minmax(140px, 1fr)); }
    }
  `,
})
export class ShellComponent implements OnInit, OnDestroy {
  protected auth = inject(AuthService);
  protected rt = inject(RealtimeService);
  protected nav = computed(() => NAV.filter(i => this.auth.hasRole(...i.roles)));

  ngOnInit() { this.rt.start(); }
  ngOnDestroy() { this.rt.stop(); }
}
