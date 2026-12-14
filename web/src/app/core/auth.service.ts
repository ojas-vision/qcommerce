import { HttpClient } from '@angular/common/http';
import { Injectable, computed, inject, signal } from '@angular/core';
import { Router } from '@angular/router';
import { firstValueFrom } from 'rxjs';
import { API_URL } from './config';
import { AuthResponse, OtpRequestResponse, Role, User } from './models';

const STORAGE_KEY = 'nimbu.session';

interface Session { accessToken: string; accessTokenExpiresAt: string; refreshToken: string; user: User; }

/**
 * Holds the signed-in user and tokens. Access tokens live 30 minutes; the interceptor calls refresh()
 * when one expires. Tokens are kept in localStorage for simplicity. For a hardened production setup
 * move the refresh token to an httpOnly cookie.
 */
@Injectable({ providedIn: 'root' })
export class AuthService {
  private http = inject(HttpClient);
  private router = inject(Router);
  private session = signal<Session | null>(this.load());
  private refreshing: Promise<boolean> | null = null;

  readonly user = computed(() => this.session()?.user ?? null);
  readonly isLoggedIn = computed(() => this.session() !== null);
  readonly roles = computed(() => this.user()?.roles ?? []);

  get accessToken(): string | null { return this.session()?.accessToken ?? null; }

  hasRole(...roles: Role[]): boolean { return roles.some(r => this.roles().includes(r)); }

  /** Staff and admins can use the web console; customers and riders use the mobile app. */
  readonly canUseConsole = computed(() => this.hasRole('Admin', 'StoreStaff'));

  requestOtp(phone: string) {
    return firstValueFrom(this.http.post<OtpRequestResponse>(`${API_URL}/api/auth/otp/request`, { phone }));
  }

  async verifyOtp(phone: string, code: string) {
    const res = await firstValueFrom(this.http.post<AuthResponse>(`${API_URL}/api/auth/otp/verify`, { phone, code }));
    this.save(res);
    return res.user;
  }

  /** Swaps the refresh token for a new pair. Concurrent callers share one request. */
  refresh(): Promise<boolean> {
    const current = this.session();
    if (!current) return Promise.resolve(false);
    this.refreshing ??= firstValueFrom(
      this.http.post<AuthResponse>(`${API_URL}/api/auth/refresh`, { refreshToken: current.refreshToken }),
    ).then(res => { this.save(res); return true; })
     .catch(() => { this.clear(); return false; })
     .finally(() => { this.refreshing = null; });
    return this.refreshing;
  }

  /** Re-reads the profile, e.g. after an admin changes this user's roles. */
  async reloadUser() {
    const current = this.session();
    if (!current) return;
    await this.refresh();
  }

  async logout() {
    const current = this.session();
    this.clear();
    if (current) this.http.post(`${API_URL}/api/auth/logout`, { refreshToken: current.refreshToken }).subscribe({ error: () => {} });
    await this.router.navigateByUrl('/login');
  }

  isAccessTokenExpired(): boolean {
    const s = this.session();
    return !s || new Date(s.accessTokenExpiresAt).getTime() - 30_000 < Date.now();
  }

  private save(res: AuthResponse) {
    const s: Session = { accessToken: res.accessToken, accessTokenExpiresAt: res.accessTokenExpiresAt, refreshToken: res.refreshToken, user: res.user };
    localStorage.setItem(STORAGE_KEY, JSON.stringify(s));
    this.session.set(s);
  }

  private clear() {
    localStorage.removeItem(STORAGE_KEY);
    this.session.set(null);
  }

  private load(): Session | null {
    try { return JSON.parse(localStorage.getItem(STORAGE_KEY) ?? 'null'); } catch { return null; }
  }
}
