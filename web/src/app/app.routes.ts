import { Routes } from '@angular/router';
import { authGuard, homeRedirect, roleGuard } from './core/guards';
import { ShellComponent } from './layout/shell.component';

export const routes: Routes = [
  { path: 'login', loadComponent: () => import('./pages/login.page').then(m => m.LoginPage) },
  {
    path: '',
    component: ShellComponent,
    canActivate: [authGuard],
    children: [
      { path: '', pathMatch: 'full', canActivate: [homeRedirect], children: [] },
      { path: 'no-access', loadComponent: () => import('./pages/no-access.page').then(m => m.NoAccessPage) },

      // Store staff and admins
      { path: 'store', canActivate: [roleGuard('StoreStaff', 'Admin')], loadComponent: () => import('./pages/store-desk.page').then(m => m.StoreDeskPage) },
      { path: 'inventory', canActivate: [roleGuard('StoreStaff', 'Admin')], loadComponent: () => import('./pages/inventory.page').then(m => m.InventoryPage) },
      { path: 'orders/:id', canActivate: [roleGuard('StoreStaff', 'Admin')], loadComponent: () => import('./pages/order-detail.page').then(m => m.OrderDetailPage) },

      // Admins only
      { path: 'dashboard', canActivate: [roleGuard('Admin')], loadComponent: () => import('./pages/dashboard.page').then(m => m.DashboardPage) },
      { path: 'orders', canActivate: [roleGuard('Admin')], loadComponent: () => import('./pages/orders.page').then(m => m.OrdersPage) },
      { path: 'users', canActivate: [roleGuard('Admin')], loadComponent: () => import('./pages/users.page').then(m => m.UsersPage) },
      { path: 'products', canActivate: [roleGuard('Admin')], loadComponent: () => import('./pages/products.page').then(m => m.ProductsPage) },
      { path: 'categories', canActivate: [roleGuard('Admin')], loadComponent: () => import('./pages/categories.page').then(m => m.CategoriesPage) },
      { path: 'stores', canActivate: [roleGuard('Admin')], loadComponent: () => import('./pages/stores.page').then(m => m.StoresPage) },
    ],
  },
  { path: '**', redirectTo: '' },
];
