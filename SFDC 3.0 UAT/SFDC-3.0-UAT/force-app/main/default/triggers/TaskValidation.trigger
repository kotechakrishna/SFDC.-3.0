trigger TaskValidation on Task (before insert, before update) {
    
    // ─── Step 1: Collect Owner Ids from qualifying Tasks ───────────────────
    Set<Id> ownerIds = new Set<Id>();
    
    for (Task t : Trigger.new) {
        if (t.RecordTypeId       == '012Ff000001arRqIAI'
            && t.ActivityDate        != null
            && t.Visit_Start_Time__c != null
            && t.Visit_End_Time__c   != null) {
            ownerIds.add(t.OwnerId);
        }
    }
    
    // ─── Exit early if no qualifying Tasks ────────────────────────────────
    if (ownerIds.isEmpty()) return;
    
    // ─── Step 2: Query existing Events for overlap check ──────────────────
    List<Event> allOwnerEvents = [
        SELECT Id, 
               Subject, 
               StartDateTime, 
               EndDateTime, 
               OwnerId, 
               Task_Id__c
        FROM   Event
        WHERE  OwnerId       IN :ownerIds
        AND    StartDateTime != null
        AND    EndDateTime   != null
    ];
    
    // ─── Exit early if no existing Events found ────────────────────────────
    if (allOwnerEvents.isEmpty()) return;
    
    // ─── Step 3: Loop through Tasks and validate overlap ──────────────────
    for (Task t : Trigger.new) {
        
        // ─── Guard Condition ───────────────────────────────────────────────
        if (t.RecordTypeId       != '012Ff000001arRqIAI'
            || t.ActivityDate        == null
            || t.Visit_Start_Time__c == null
            || t.Visit_End_Time__c   == null) {
            continue;
        }
        
        // ─── Skip if no relevant fields changed on Update ──────────────────
        if (Trigger.isUpdate) {
            Task oldTask = Trigger.oldMap.get(t.Id);
            if (t.ActivityDate           == oldTask.ActivityDate
                && t.Visit_Start_Time__c == oldTask.Visit_Start_Time__c
                && t.Visit_End_Time__c   == oldTask.Visit_End_Time__c) {
                continue;
            }
        }
        
        // ─── Build DateTime ────────────────────────────────────────────────
        DateTime newStart = DateTime.newInstance(
            t.ActivityDate, 
            t.Visit_Start_Time__c
        );
        DateTime newEnd = DateTime.newInstance(
            t.ActivityDate, 
            t.Visit_End_Time__c
        );
        
        // ─── Step 4: Compare with each existing Event ─────────────────────
        for (Event existingEvt : allOwnerEvents) {
            
            // Skip if different Owner
            if (existingEvt.OwnerId != t.OwnerId) continue;
            
            // Skip if this Event belongs to same Task (for updates)
            if (existingEvt.Task_Id__c == t.Id) continue;
            
            // ─── Overlap Logic ─────────────────────────────────────────────
            Boolean overlaps = newStart < existingEvt.EndDateTime
                            && newEnd   > existingEvt.StartDateTime;
            
            // ─── Add Error if Overlap Found ────────────────────────────────
            if (overlaps) {
                t.addError(
                    '⛔ Scheduling Conflict: An existing event "'
                    + existingEvt.Subject
                    + '" already exists from '
                    + existingEvt.StartDateTime.format('MMM dd, yyyy hh:mm a')
                    + ' to '
                    + existingEvt.EndDateTime.format('MMM dd, yyyy hh:mm a')
                    + '. Please choose a different time slot.'
                );
                break;
            }
        }
    }
}