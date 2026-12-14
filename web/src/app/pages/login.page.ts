import { Component, inject, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { Router } from '@angular/router';
import { AuthService } from '../core/auth.service';
import { LogoComponent } from '../shared/ui';

/** Phone + OTP sign-in. In development the API returns the code, so it is filled in for you. */
@Component({
  selector: 'nb-login',
  imports: [FormsModule, LogoComponent],
  template: `
    <div class="wrap">
      <section class="hero">
        <nb-logo [size]="56" />
        <h1>Ojas console</h1>
        <p>Run the dark store, watch orders move in real time and manage who can do what.</p>
        <ul>
          <li><strong>Admins</strong> see every order, user and store.</li>
          <li><strong>Store staff</strong> accept, pack and hand over orders, and keep stock right.</li>
          <li><strong>Customers and riders</strong> use the Ojas mobile app.</li>
        </ul>
      </section>

      <section class="card form">
        @if (step() === 'phone') {
          <h2>Sign in</h2>
          <form (ngSubmit)="sendCode()" class="grid">
            <label class="field">Mobile number
              <div class="phone"><span>+91</span><input name="phone" [(ngModel)]="phone" inputmode="numeric" maxlength="10" placeholder="10-digit number" autofocus required /></div>
            </label>
            <button class="btn btn-primary" [disabled]="busy() || phone.length < 10">{{ busy() ? 'Sending…' : 'Send code' }}</button>
          </form>
          <div class="demo">
            <div class="small muted">Demo accounts (seed data)</div>
            @for (d of demo; track d.phone) {
              <button class="btn btn-sm" (click)="phone = d.phone; sendCode()">{{ d.label }} · {{ d.phone }}</button>
            }
          </div>
        } @else {
          <h2>Enter the code</h2>
          <p class="muted">We sent a 6-digit code to +91 {{ phone }}.
            @if (devCode()) { <br /><span class="dev">Development mode: the code is <b>{{ devCode() }}</b></span> }
          </p>
          <form (ngSubmit)="verify()" class="grid">
            <input name="code" [(ngModel)]="code" inputmode="numeric" maxlength="6" placeholder="6-digit code" class="code" autofocus required />
            <button class="btn btn-primary" [disabled]="busy() || code.length < 4">{{ busy() ? 'Checking…' : 'Sign in' }}</button>
            <button type="button" class="btn btn-ghost" (click)="step.set('phone'); code = ''">Use another number</button>
          </form>
        }
      </section>
    </div>
  `,
  styles: `
    .wrap { min-height: 100vh; display: grid; grid-template-columns: 1.1fr 1fr; align-items: center; gap: 40px; padding: 40px max(24px, 8vw);
      background: radial-gradient(circle at 15% 20%, #FFE3C7 0, transparent 42%), radial-gradient(circle at 85% 85%, #FFF1C2 0, transparent 38%), linear-gradient(160deg, #FFF9F3, #FFEFE2); }
    .hero h1 { font-size: 34px; margin: 18px 0 8px; letter-spacing: -.5px; }
    .hero p { font-size: 16px; color: var(--ink-2); max-width: 440px; }
    .hero ul { padding-left: 18px; color: var(--ink-2); line-height: 1.8; }
    .form { padding: 28px; display: grid; gap: 16px; max-width: 420px; width: 100%; }
    .phone { display: flex; align-items: center; border: 1px solid var(--line); border-radius: 9px; overflow: hidden; background: #fff; }
    .phone span { padding: 0 10px; color: var(--ink-3); font-weight: 600; }
    .phone input { border: none; flex: 1; }
    .code { font-size: 22px; letter-spacing: 8px; height: 48px; text-align: center; }
    .demo { display: grid; gap: 6px; padding-top: 12px; border-top: 1px dashed var(--line); }
    .demo .btn { justify-content: flex-start; }
    .dev { color: var(--brand-700); }
    @media (max-width: 820px) { .wrap { grid-template-columns: 1fr; } }
  `,
})
export class LoginPage {
  private auth = inject(AuthService);
  private router = inject(Router);

  protected step = signal<'phone' | 'code'>('phone');
  protected busy = signal(false);
  protected devCode = signal<string | null>(null);
  protected phone = '';
  protected code = '';

  protected demo = [
    { label: 'Admin', phone: '9000000001' },
    { label: 'Store staff', phone: '9000000002' },
    { label: 'Rider (mobile app)', phone: '9000000003' },
    { label: 'Customer (mobile app)', phone: '9000000004' },
  ];

  async sendCode() {
    this.busy.set(true);
    try {
      const res = await this.auth.requestOtp(this.phone);
      this.devCode.set(res.devCode);
      this.code = res.devCode ?? '';
      this.step.set('code');
    } catch { /* toast shown by interceptor */ } finally { this.busy.set(false); }
  }

  async verify() {
    this.busy.set(true);
    try {
      await this.auth.verifyOtp(this.phone, this.code);
      await this.router.navigateByUrl('/');
    } catch { /* toast shown */ } finally { this.busy.set(false); }
  }
}
