import { inject } from '@angular/core';
import { CanActivateFn, Router } from '@angular/router';
import { AuthService } from './auth.service';
import { Role } from './models';

export const authGuard: CanActivateFn = () => {
  const auth = inject(AuthService);
  return auth.isLoggedIn() ? true : inject(Router).parseUrl('/login');
};

/** Lets the route through only if the user holds one of the roles; otherwise sends them home. */
export const roleGuard = (...roles: Role[]): CanActivateFn => () => {
  const auth = inject(AuthService);
  return auth.hasRole(...roles) ? true : inject(Router).parseUrl('/');
};

/** Home page depends on role: admins see the dashboard, store staff the order desk. */
export const homeRedirect: CanActivateFn = () => {
  const auth = inject(AuthService);
  const router = inject(Router);
  if (auth.hasRole('Admin')) return router.parseUrl('/dashboard');
  if (auth.hasRole('StoreStaff')) return router.parseUrl('/store');
  return router.parseUrl('/no-access');
};
