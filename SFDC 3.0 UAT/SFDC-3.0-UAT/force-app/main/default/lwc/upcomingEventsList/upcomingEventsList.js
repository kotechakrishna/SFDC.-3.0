import { LightningElement, api, wire } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';
import getUpcomingEvents from '@salesforce/apex/UpcomingEventsController.getUpcomingEvents';

export default class UpcomingEventsList extends NavigationMixin(LightningElement) {
@api numberOfEvents = 50;
@api listHeight = 320; // used to control the scrollable area height

loading = true;
events = [];
error;

@wire(getUpcomingEvents, { limitSize: '$numberOfEvents' })
wiredEvents({ data, error }) {
if (data) {
this.events = data.map((evt) => {
return {
Id: evt.Id,
Subject: evt.Subject,
StartDateTime: evt.StartDateTime,
EndDateTime: evt.EndDateTime,
IsAllDayEvent: evt.IsAllDayEvent,
formattedTime: this.formatRange(evt.StartDateTime, evt.EndDateTime, evt.IsAllDayEvent)
};
});
this.error = undefined;
} else if (error) {
this.error = error;
this.events = [];
}
this.loading = false;
}

formatRange(startDt, endDt, isAllDay) {
try {
if (isAllDay) {
const date = new Date(startDt);
const dateStr = new Intl.DateTimeFormat(this.locale, {
year: 'numeric',
month: 'short',
day: 'numeric'
}).format(date);
return dateStr + ' (All Day)';
}
const s = new Date(startDt);
const e = new Date(endDt || startDt);
const dateStr = new Intl.DateTimeFormat(this.locale, {
year: 'numeric',
month: 'short',
day: 'numeric'
}).format(s);
const timeFormatter = new Intl.DateTimeFormat(this.locale, {
hour: 'numeric',
minute: '2-digit'
});
return dateStr + ', ' + timeFormatter.format(s) + ' - ' + timeFormatter.format(e);
} catch (err) {
return '';
}
}

get locale() {
return Intl.DateTimeFormat().resolvedOptions().locale;
}

get hasEvents() {
return !this.loading && this.events && this.events.length > 0;
}

get showEmpty() {
return !this.loading && !this.error && (!this.events || this.events.length === 0);
}

get scrollContainerStyle() {
const h = Number(this.listHeight) || 320;
return 'max-height: ' + h + 'px; overflow-y: auto;';
}

handleClick(event) {
const id = event.currentTarget && event.currentTarget.dataset ? event.currentTarget.dataset.id : null;
if (!id) {
return;
}
this[NavigationMixin.Navigate]({
type: 'standard__recordPage',
attributes: {
recordId: id,
objectApiName: 'Event',
actionName: 'view'
}
});
}
}