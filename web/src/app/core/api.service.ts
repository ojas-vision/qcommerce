import { HttpClient, HttpParams } from '@angular/common/http';
import { Injectable, inject } from '@angular/core';
import { firstValueFrom } from 'rxjs';
import { API_URL } from './config';
import { Category, Dashboard, DeleteResult, InventoryRow, Order, OrderSummary, Paged, Product, Role, Store, User, AppNotification } from './models';

type Query = Record<string, string | number | boolean | null | undefined>;

function params(q: Query = {}): HttpParams {
  let p = new HttpParams();
  for (const [k, v] of Object.entries(q)) if (v !== null && v !== undefined && v !== '') p = p.set(k, String(v));
  return p;
}

/** Typed wrappers around every endpoint the web console uses. All return Promises for easy async/await. */
@Injectable({ providedIn: 'root' })
export class ApiService {
  private http = inject(HttpClient);

  private get<T>(path: string, q?: Query) { return firstValueFrom(this.http.get<T>(`${API_URL}${path}`, { params: params(q) })); }
  private post<T>(path: string, body: unknown = {}, q?: Query) { return firstValueFrom(this.http.post<T>(`${API_URL}${path}`, body, { params: params(q) })); }
  private put<T>(path: string, body: unknown, q?: Query) { return firstValueFrom(this.http.put<T>(`${API_URL}${path}`, body, { params: params(q) })); }
  private del<T = unknown>(path: string) { return firstValueFrom(this.http.delete<T>(`${API_URL}${path}`)); }

  // Admin
  dashboard() { return this.get<Dashboard>('/api/admin/dashboard'); }

  // Notifications (the bell)
  notifications() { return this.get<Paged<AppNotification>>('/api/notifications', { pageSize: 30 }); }
  unreadNotifications() { return this.get<{ count: number }>('/api/notifications/unread-count'); }
  readNotification(id: string) { return this.post<void>(`/api/notifications/${id}/read`); }
  readAllNotifications() { return this.post<void>('/api/notifications/read-all'); }
  testNotification() { return this.post<{ devices: number; pushEnabled: boolean }>('/api/notifications/test'); }
  adminOrders(q: Query) { return this.get<Paged<OrderSummary>>('/api/admin/orders', q); }
  adminCancel(id: string, reason: string) { return this.post<Order>(`/api/admin/orders/${id}/cancel`, { reason }); }
  order(id: string) { return this.get<Order>(`/api/orders/${id}`); }

  users(q: Query) { return this.get<Paged<User>>('/api/admin/users', q); }
  createUser(body: { phone: string; name?: string; roles: Role[]; storeId?: string | null }) { return this.post<User>('/api/admin/users', body); }
  setRoles(id: string, roles: Role[], storeId: string | null) { return this.put<User>(`/api/admin/users/${id}/roles`, { roles, storeId }); }
  setActive(id: string, isActive: boolean) { return this.put<User>(`/api/admin/users/${id}/active`, { isActive }); }

  stores() { return this.get<Store[]>('/api/admin/stores'); }
  saveStore(s: Partial<Store>) { return s.id ? this.put<Store>(`/api/admin/stores/${s.id}`, s) : this.post<Store>('/api/admin/stores', s); }

  categories() { return this.get<Category[]>('/api/admin/categories'); }
  saveCategory(c: Partial<Category>) { return c.id ? this.put<Category>(`/api/admin/categories/${c.id}`, c) : this.post<Category>('/api/admin/categories', c); }

  products(q: Query) { return this.get<Paged<Product>>('/api/admin/products', q); }
  saveProduct(p: Partial<Product>) { return p.id ? this.put<Product>(`/api/admin/products/${p.id}`, p) : this.post<Product>('/api/admin/products', p); }
  deleteProduct(id: string) { return this.del<DeleteResult>(`/api/admin/products/${id}`); }
  deleteCategory(id: string) { return this.del<DeleteResult>(`/api/admin/categories/${id}`); }

  // Store staff (admins pass storeId)
  storeQueue(q: Query) { return this.get<Paged<OrderSummary>>('/api/store/orders', q); }
  storeAction(id: string, action: 'accept' | 'start-packing' | 'ready' | 'reject', reason?: string) {
    return this.post<Order>(`/api/store/orders/${id}/${action}`, action === 'reject' ? { reason } : {});
  }
  inventory(q: Query) { return this.get<Paged<InventoryRow>>('/api/store/inventory', q); }
  setStock(productId: string, quantity: number, storeId?: string | null) { return this.put<InventoryRow>(`/api/store/inventory/${productId}`, { quantity }, { storeId }); }
  adjustStock(productId: string, delta: number, storeId?: string | null) { return this.post<InventoryRow>(`/api/store/inventory/${productId}/adjust`, { delta }, { storeId }); }
}
