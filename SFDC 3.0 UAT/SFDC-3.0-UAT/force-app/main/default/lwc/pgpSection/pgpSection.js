import { LightningElement, api } from 'lwc';

/**
 * Collapsible card. Click the title to open / close it.
 *
 * title       header text
 * expanded    initial state (default collapsed); the user's choice is kept afterwards
 * flush       no body padding (for tables)
 * slot "actions"  controls on the right of the header (clicks there do not toggle)
 * default slot    body
 */
export default class PgpSection extends LightningElement {
    @api title;
    @api flush = false;

    open = false;
    touched = false;

    @api
    get expanded() {
        return this.open;
    }
    set expanded(value) {
        if (!this.touched) {
            this.open = !!value;
        }
    }

    get chevron() {
        return this.open ? 'utility:chevrondown' : 'utility:chevronright';
    }

    get ariaExpanded() {
        return String(this.open);
    }

    get sectionClass() {
        return this.open ? 'sec open' : 'sec';
    }

    get bodyClass() {
        let cls = this.flush ? 'body flush' : 'body';
        if (!this.open) {
            cls += ' closed';
        }
        return cls;
    }

    handleToggle() {
        this.touched = true;
        this.open = !this.open;
    }
}