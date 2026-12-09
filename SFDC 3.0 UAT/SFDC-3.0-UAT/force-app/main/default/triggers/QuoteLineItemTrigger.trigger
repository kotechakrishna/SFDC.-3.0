trigger QuoteLineItemTrigger on QuoteLineItem (before insert, before update, after insert, after update, after delete) {
    new MetadataTriggerHandler().run();

    /*if (Trigger.isBefore) {
        if (Trigger.isInsert || Trigger.isUpdate) {
            QuoteLineItemTriggerHandler.handleBeforeInsertOrUpdate(Trigger.new);
        } 
    }*/

   /* if (Trigger.isAfter) {
        if (Trigger.isUpdate) {
            QuoteLineItemTriggerHandler.handleAfterUpdate(Trigger.new);
        }
    }*/


    // Commented by Deepak A - 21/10/2024
    /*if (Trigger.isAfter && Trigger.isInsert) {
        QuoteLineItemController.syncQuoteLineItems(Trigger.new, null);
    }

    if (Trigger.isAfter && Trigger.isUpdate) {
        //QuoteLineItemController.syncQuoteLineItems(Trigger.new, trigger.oldMap);
    }

    if (Trigger.isBefore && Trigger.isInsert) {
        QuoteLineItemController.preventProductAddition(Trigger.new);
    }*/
}