import { Component, computed, input, output } from '@angular/core';
import { OrderStatus, STATUS_LABEL } from '../core/models';

/** The Nimbu mark (same artwork as branding/nimbu-logo.svg). */
@Component({
  selector: 'nb-logo',
  template: `
    <svg [attr.width]="size()" [attr.height]="size()" viewBox="0 0 64 64" aria-hidden="true">
      <rect width="64" height="64" rx="16" fill="#0B6B3A"/>
      <circle cx="32" cy="33" r="20" fill="#FFD23F"/>
      <circle cx="32" cy="33" r="16.5" fill="#FFF3B0"/>
      <g stroke="#FFD23F" stroke-width="2.4" stroke-linecap="round">
        <line x1="32" y1="33" x2="32" y2="18"/><line x1="32" y1="33" x2="45" y2="25.5"/>
        <line x1="32" y1="33" x2="45" y2="40.5"/><line x1="32" y1="33" x2="32" y2="48"/>
        <line x1="32" y1="33" x2="19" y2="40.5"/><line x1="32" y1="33" x2="19" y2="25.5"/>
      </g>
      <circle cx="32" cy="33" r="2.6" fill="#FFD23F"/>
      <path d="M42 9c6 0 10 3 11 8-5 1-10-1-12-5z" fill="#7BD389"/>
    </svg>
  `,
  styles: `:host { display: inline-flex; }`,
})
export class LogoComponent {
  size = input(32);
}

@Component({
  selector: 'nb-status',
  template: `<span class="badge" [class]="'badge badge-' + status()">{{ label() }}</span>`,
})
export class StatusBadgeComponent {
  status = input.required<OrderStatus>();
  label = computed(() => STATUS_LABEL[this.status()] ?? this.status());
}

@Component({
  selector: 'nb-pager',
  template: `
    <div class="pager">
      <span>{{ total() }} {{ total() === 1 ? 'result' : 'results' }}</span>
      <span class="spacer"></span>
      <button class="btn btn-sm" [disabled]="page() <= 1" (click)="pageChange.emit(page() - 1)">‹ Prev</button>
      <span>Page {{ page() }} of {{ totalPages() || 1 }}</span>
      <button class="btn btn-sm" [disabled]="page() >= totalPages()" (click)="pageChange.emit(page() + 1)">Next ›</button>
    </div>
  `,
})
export class PagerComponent {
  page = input(1);
  totalPages = input(1);
  total = input(0);
  pageChange = output<number>();
}

@Component({
  selector: 'nb-modal',
  template: `
    <div class="backdrop" (click)="close.emit()">
      <div class="modal" role="dialog" aria-modal="true" (click)="$event.stopPropagation()">
        <div class="modal-head"><h2>{{ title() }}</h2><button class="btn btn-ghost btn-sm" (click)="close.emit()" aria-label="Close">✕</button></div>
        <div class="modal-body"><ng-content /></div>
        <div class="modal-foot"><ng-content select="[footer]" /></div>
      </div>
    </div>
  `,
})
export class ModalComponent {
  title = input('');
  close = output<void>();
}
