import { Component, inject } from '@angular/core';
import { Router } from '@angular/router';
import { AuthService } from '../core/auth.service';
import { LogoComponent } from '../shared/ui';

@Component({
  selector: 'nb-no-access',
  imports: [LogoComponent],
  template: `
    <div class="page">
      <div class="card card-pad box">
        <nb-logo [size]="48" />
        <h1>This console is for store staff and admins</h1>
        <p class="muted">You are signed in as <b>{{ auth.roles().join(' + ') }}</b>. Customers shop and riders deliver in the Nimbu mobile app.
          If you should have staff access, ask an admin to add the role under <i>Users &amp; roles</i>, then sign in again.</p>
        <div class="row"><button class="btn" (click)="recheck()">Check again</button><button class="btn btn-ghost" (click)="auth.logout()">Sign out</button></div>
      </div>
    </div>
  `,
  styles: `.box { max-width: 560px; display: grid; gap: 12px; justify-items: start; margin-top: 40px; }`,
})
export class NoAccessPage {
  protected auth = inject(AuthService);
  private router = inject(Router);

  /** Refreshing the token re-reads roles from the server, so a role an admin just granted shows up. */
  async recheck() {
    await this.auth.reloadUser();
    if (this.auth.canUseConsole()) await this.router.navigateByUrl('/');
  }
}
