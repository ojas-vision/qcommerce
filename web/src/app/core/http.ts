import { HttpErrorResponse, HttpInterceptorFn, HttpRequest } from '@angular/common/http';
import { inject } from '@angular/core';
import { Router } from '@angular/router';
import { catchError, from, switchMap, throwError } from 'rxjs';
import { AuthService } from './auth.service';
import { API_URL } from './config';
import { ToastService } from './toast.service';

/** Turns an API error (RFC 7807 problem+json) into one readable sentence. */
export function errorMessage(err: unknown): string {
  if (err instanceof HttpErrorResponse) {
    if (err.status === 0) return 'Cannot reach the server. Is the API running? (On Render free plan it may take ~50 s to wake up.)';
    const body = err.error;
    if (body?.errors) return Object.values(body.errors as Record<string, string[]>).flat().join(' ');
    return body?.title ?? body?.detail ?? `Request failed (${err.status}).`;
  }
  return err instanceof Error ? err.message : 'Something went wrong.';
}

const withToken = (req: HttpRequest<unknown>, token: string | null) =>
  token ? req.clone({ setHeaders: { Authorization: `Bearer ${token}` } }) : req;

/**
 * Adds the bearer token to API calls, refreshes an expired token first, retries once after a 401,
 * and shows a toast for any other error.
 */
export const authInterceptor: HttpInterceptorFn = (req, next) => {
  const auth = inject(AuthService);
  const toast = inject(ToastService);
  const router = inject(Router);

  const isApi = req.url.startsWith(API_URL);
  const isAuthCall = req.url.includes('/api/auth/');
  if (!isApi || isAuthCall) {
    return next(req).pipe(catchError(err => { if (isApi) toast.error(errorMessage(err)); return throwError(() => err); }));
  }

  const send = () => next(withToken(req, auth.accessToken));
  const start = auth.isLoggedIn() && auth.isAccessTokenExpired() ? from(auth.refresh()).pipe(switchMap(send)) : send();

  return start.pipe(
    catchError((err: unknown) => {
      if (err instanceof HttpErrorResponse && err.status === 401 && auth.isLoggedIn()) {
        return from(auth.refresh()).pipe(switchMap(ok => {
          if (ok) return send();
          router.navigateByUrl('/login');
          return throwError(() => err);
        }));
      }
      return throwError(() => err);
    }),
    catchError((err: unknown) => {
      if (!(err instanceof HttpErrorResponse && err.status === 401)) toast.error(errorMessage(err));
      return throwError(() => err);
    }),
  );
};
