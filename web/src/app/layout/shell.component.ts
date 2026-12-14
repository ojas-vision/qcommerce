import { Component, OnDestroy, OnInit, computed, inject } from '@angular/core';
import { RouterLink, RouterLinkActive, RouterOutlet } from '@angular/router';
import { AuthService } from '../core/auth.service';
import { Role } from '../core/models';
import { RealtimeService } from '../core/realtime.service';
import { LogoComponent } from '../shared/ui';

interface NavItem { path: string; label: string; icon: string; roles: Role[]; section: 'Operations' | 'Masters'; }

/** One console for every staff role: the menu only shows what the signed-in user's roles allow. */
const NAV: NavItem[] = [
  { path: '/dashboard', label: 'Dashboard', icon: '📊', roles: ['Admin'], section: 'Operations' },
  { path: '/store', label: 'Order desk', icon: '🛎️', roles: ['StoreStaff', 'Admin'], section: 'Operations' },
  { path: '/inventory', label: 'Stock', icon: '📦', roles: ['StoreStaff', 'Admin'], section: 'Operations' },
  { path: '/orders', label: 'All orders', icon: '🧾', roles: ['Admin'], section: 'Operations' },
  // Masters: the catalogue and setup data everything else uses.
  { path: '/categories', label: 'Categories', icon: '🗂️', roles: ['Admin'], section: 'Masters' },
  { path: '/products', label: 'Products', icon: '🥨', roles: ['Admin'], section: 'Masters' },
  { path: '/stores', label: 'Stores', icon: '🏬', roles: ['Admin'], section: 'Masters' },
  { path: '/users', label: 'Users & roles', icon: '👥', roles: ['Admin'], section: 'Masters' },
];

@Component({
  selector: 'nb-shell',
  imports: [RouterOutlet, RouterLink, RouterLinkActive, LogoComponent],
  template: `
    <aside class="side">
      <a class="brand" routerLink="/"><nb-logo [size]="34" /><span>Ojas<small>console</small></span></a>
      <nav>
        @for (item of nav(); track item.path; let i = $index) {
          @if (i === 0 || nav()[i - 1].section !== item.section) { <div class="section">{{ item.section }}</div> }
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
    .side { background: var(--sidebar); color: #F3E3D6; display: flex; flex-direction: column; padding: 18px 14px; position: sticky; top: 0; height: 100vh; }
    .brand { display: flex; align-items: center; gap: 10px; color: #fff; font-size: 19px; font-weight: 800; letter-spacing: -.3px; padding: 4px 8px 18px; text-decoration: none; }
    .brand small { display: block; font-size: 11px; font-weight: 500; color: var(--accent-400); letter-spacing: .5px; text-transform: uppercase; }
    nav { display: grid; gap: 2px; }
    .section { font-size: 10.5px; font-weight: 700; letter-spacing: .8px; text-transform: uppercase; color: #A8886F; padding: 14px 10px 4px; }
    .section:first-child { padding-top: 0; }
    @media (max-width: 760px) { .section { grid-column: 1 / -1; } }
    nav a { display: flex; align-items: center; gap: 10px; padding: 9px 10px; border-radius: 9px; color: #E6D2C3; font-weight: 550; text-decoration: none; }
    nav a:hover { background: rgb(255 255 255 / 7%); }
    nav a.active { background: linear-gradient(135deg, #FF913C, #D63A14); color: #fff; box-shadow: 0 4px 14px rgb(214 58 20 / 35%); }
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
