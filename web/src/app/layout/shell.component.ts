import { Component, OnDestroy, OnInit, computed, inject, signal } from '@angular/core';
import { RouterLink, RouterLinkActive, RouterOutlet } from '@angular/router';
import { AuthService } from '../core/auth.service';
import { NotificationsService } from '../core/notifications.service';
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
      <div class="top">
        <a class="brand" routerLink="/"><nb-logo [size]="34" /><span>Ojas<small>console</small></span></a>
        <button class="bell" (click)="toggleInbox()" [class.has]="notes.unread() > 0" title="Notifications" aria-label="Notifications">
          🔔@if (notes.unread() > 0) { <span class="count">{{ notes.unread() > 9 ? '9+' : notes.unread() }}</span> }
        </button>
      </div>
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

    @if (inboxOpen()) {
      <div class="scrim" (click)="inboxOpen.set(false)"></div>
      <section class="inbox" role="dialog" aria-label="Notifications">
        <header>
          <strong>Notifications</strong>
          @if (notes.unread() > 0) { <button class="link" (click)="notes.markAllRead()">Mark all read</button> }
        </header>
        @if (notes.desktopPermission() === 'default') {
          <div class="desk">
            <span>Get a desktop pop-up for new orders, even when this tab is in the background.</span>
            <button class="btn btn-sm btn-primary" (click)="notes.enableDesktop()">Turn on</button>
          </div>
        } @else if (notes.desktopPermission() === 'denied') {
          <div class="desk muted small">Desktop pop-ups are blocked for this site. Allow them from the lock icon in the address bar.</div>
        }
        <div class="list">
          @for (n of notes.items(); track n.id) {
            <button class="item" [class.unread]="!n.read" (click)="openNote(n)">
              <span class="ic">{{ icon(n.kind) }}</span>
              <span class="txt"><b>{{ n.title }}</b><span>{{ n.body }}</span><small>{{ ago(n.createdAt) }}</small></span>
            </button>
          } @empty {
            <div class="empty">{{ notes.loading() ? 'Loading…' : 'No notifications yet. New orders and order updates show up here.' }}</div>
          }
        </div>
      </section>
    }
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
    .top { display: flex; align-items: flex-start; justify-content: space-between; }
    .bell { position: relative; background: rgb(255 255 255 / 8%); border: 0; border-radius: 10px; width: 36px; height: 36px; font-size: 17px; cursor: pointer; margin-top: 2px; }
    .bell:hover { background: rgb(255 255 255 / 15%); }
    .bell.has { animation: ring 1.2s ease 1; }
    .count { position: absolute; top: -5px; right: -5px; min-width: 18px; height: 18px; padding: 0 4px; border-radius: 9px; background: var(--accent-400); color: #2A160D; font-size: 11px; font-weight: 800; display: grid; place-items: center; }
    @keyframes ring { 0%,100% { transform: rotate(0) } 20% { transform: rotate(14deg) } 40% { transform: rotate(-12deg) } 60% { transform: rotate(8deg) } 80% { transform: rotate(-4deg) } }
    .scrim { position: fixed; inset: 0; z-index: 40; }
    .inbox { position: fixed; z-index: 41; left: 240px; top: 14px; width: min(380px, calc(100vw - 24px)); max-height: calc(100vh - 28px); display: flex; flex-direction: column; background: #fff; border-radius: 16px; box-shadow: 0 18px 50px rgb(42 22 13 / 28%); overflow: hidden; }
    .inbox header { display: flex; justify-content: space-between; align-items: center; padding: 14px 16px; border-bottom: 1px solid var(--line); font-size: 16px; }
    .link { background: none; border: 0; color: var(--brand-600); font-weight: 650; cursor: pointer; }
    .desk { display: flex; gap: 10px; align-items: center; padding: 10px 16px; background: var(--accent-100, #FFF4D1); font-size: 13px; }
    .list { overflow: auto; }
    .item { display: flex; gap: 12px; width: 100%; text-align: left; padding: 12px 16px; border: 0; border-bottom: 1px solid var(--line); background: #fff; cursor: pointer; font: inherit; color: inherit; }
    .item:hover { background: #FFF9F3; }
    .item.unread { background: var(--brand-50, #FFF3EA); }
    .ic { width: 36px; height: 36px; flex: none; border-radius: 11px; display: grid; place-items: center; background: linear-gradient(135deg, #FF913C, #D63A14); font-size: 17px; }
    .txt { display: grid; gap: 2px; font-size: 13.5px; }
    .txt span { color: var(--ink-2, #6B5448); }
    .txt small { color: var(--ink-3, #9A8578); font-size: 12px; }
    .empty { padding: 28px 16px; text-align: center; color: var(--ink-3, #9A8578); }
    @media (max-width: 760px) { .inbox { left: 12px; } }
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

  protected notes = inject(NotificationsService);
  protected inboxOpen = signal(false);

  ngOnInit() { this.rt.start(); this.notes.start(); }
  ngOnDestroy() { this.rt.stop(); this.notes.stop(); }

  protected toggleInbox() {
    this.inboxOpen.update(v => !v);
    if (this.inboxOpen()) this.notes.load().catch(() => {});
  }

  protected openNote(n: Parameters<NotificationsService['open']>[0]) {
    this.inboxOpen.set(false);
    this.notes.open(n);
  }

  protected icon(kind: string) {
    return ({ 'order.new': '🛎️', 'order.accepted': '✅', 'order.rider': '🛵', 'delivery.available': '🛵', 'delivery.ready': '📦',
      'order.out': '🚀', 'order.delivered': '🎉', 'order.cancelled': '✖️', 'delivery.cancelled': '✖️' } as Record<string, string>)[kind] ?? '🔔';
  }

  protected ago(iso: string) {
    const s = (Date.now() - new Date(iso).getTime()) / 1000;
    if (s < 60) return 'Just now';
    if (s < 3600) return `${Math.floor(s / 60)} min ago`;
    if (s < 86400) return `${Math.floor(s / 3600)} h ago`;
    return new Date(iso).toLocaleString('en-IN', { day: 'numeric', month: 'short', hour: 'numeric', minute: '2-digit' });
  }
}
