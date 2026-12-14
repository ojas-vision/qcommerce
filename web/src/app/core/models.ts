// Shapes returned by the Ojas API (see backend DTOs). Kept by hand; at scale generate them from /openapi/v1.json.

export type Role = 'Customer' | 'Rider' | 'StoreStaff' | 'Admin';
export const ALL_ROLES: Role[] = ['Customer', 'Rider', 'StoreStaff', 'Admin'];

export type OrderStatus =
  | 'PendingPayment' | 'Placed' | 'Accepted' | 'Packing' | 'ReadyForPickup'
  | 'OutForDelivery' | 'Delivered' | 'Cancelled' | 'Rejected';

export interface Paged<T> { items: T[]; page: number; pageSize: number; total: number; totalPages: number; }

export interface StoreRef { id: string; name: string; }

export interface User {
  id: string; phone: string; name: string | null; email: string | null;
  roles: Role[]; store: StoreRef | null; isActive: boolean; createdAt: string;
}

export interface AuthResponse { accessToken: string; accessTokenExpiresAt: string; refreshToken: string; user: User; }
export interface OtpRequestResponse { phone: string; expiresInSeconds: number; devCode: string | null; }

export interface Store {
  id: string; name: string; address: string; latitude: number; longitude: number; serviceRadiusKm: number; isOpen: boolean;
}

export interface Category {
  id: string; name: string; slug: string; imageUrl: string | null; icon: string | null; color: string; sortOrder: number; isActive: boolean;
}

export interface Product {
  id: string; categoryId: string; categoryName: string; name: string; description: string | null;
  imageUrl: string | null; icon: string | null; unit: string; mrp: number; price: number; discountPercent: number;
  isActive: boolean; stock: number;
}

export interface DeleteResult { deleted: boolean; hidden: boolean; message: string; }

export interface InventoryRow {
  productId: string; productName: string; categoryName: string; unit: string; imageUrl: string | null; icon: string | null;
  price: number; quantity: number; updatedAt: string | null;
}

export interface OrderSummary {
  id: string; orderNumber: string; status: OrderStatus; slotType: string; scheduledFor: string | null;
  total: number; paymentMethod: string; paymentStatus: string; itemCount: number; customerName: string | null;
  storeName: string; storeId: string; riderId: string | null; riderName: string | null; addressText: string;
  createdAt: string; updatedAt: string;
}

export interface Person { id: string; name: string | null; phone: string; }

export interface Order {
  id: string; orderNumber: string; status: OrderStatus; slotType: string; scheduledFor: string | null;
  addressText: string; deliveryLatitude: number; deliveryLongitude: number;
  subtotal: number; deliveryFee: number; handlingFee: number; total: number;
  paymentMethod: string; paymentStatus: string; deliveryCode: string | null; cancelReason: string | null;
  customer: Person; store: { id: string; name: string; address: string; latitude: number; longitude: number };
  rider: Person | null; riderLatitude: number | null; riderLongitude: number | null;
  itemCount: number;
  items: { productId: string; productName: string; unit: string; imageUrl: string | null; icon: string | null; unitPrice: number; quantity: number; lineTotal: number }[];
  history: { status: OrderStatus; note: string | null; at: string }[];
  createdAt: string; updatedAt: string; deliveredAt: string | null;
}

export interface Dashboard {
  ordersToday: number; revenueToday: number; activeOrders: number; activeByStatus: Partial<Record<string, number>>;
  customers: number; riders: number; ridersOnline: number; storeStaff: number; stores: number; products: number;
  lowStockItems: number; avgDeliveryMinutesToday: number | null;
  last7Days: { date: string; orders: number; revenue: number }[];
  recentOrders: OrderSummary[];
}

export interface OrderEvent { orderId: string; orderNumber: string; status: OrderStatus; storeId: string; customerId: string; riderId: string | null; updatedAt: string; }
export interface RiderLocationEvent { orderId: string; latitude: number; longitude: number; at: string; }

/** Friendly labels for statuses, used everywhere in the UI. */
export const STATUS_LABEL: Record<OrderStatus, string> = {
  PendingPayment: 'Awaiting payment',
  Placed: 'New',
  Accepted: 'Accepted',
  Packing: 'Packing',
  ReadyForPickup: 'Ready for pickup',
  OutForDelivery: 'Out for delivery',
  Delivered: 'Delivered',
  Cancelled: 'Cancelled',
  Rejected: 'Rejected',
};

export interface AppNotification { id: string; kind: string; title: string; body: string; orderId: string | null; createdAt: string; read: boolean; }
