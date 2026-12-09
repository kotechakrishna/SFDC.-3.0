trigger TaskTrigger on Task (after insert, after update) {
    
    List<Event> eventsToCreate = new List<Event>();
    List<Event> eventsToUpdate = new List<Event>();
    Set<Id>     taskIdsToCheck = new Set<Id>();
    Set<Id>     ownerIds       = new Set<Id>();

    // ─── WhatId Sets for Account and Opportunity Only ─────────────────────
    Set<Id> accountIds     = new Set<Id>();
    Set<Id> opportunityIds = new Set<Id>();
    
    // ─── Step 1: Collect Owner Ids, Task Ids, and WhatIds ─────────────────
    for (Task t : Trigger.new) {
        if (t.RecordTypeId       == '012Ff000001arRqIAI'
            && t.ActivityDate        != null
            && t.Visit_Start_Time__c != null
            && t.Visit_End_Time__c   != null) {
            
            ownerIds.add(t.OwnerId);
            
            // ── Categorize WhatId for Account and Opportunity Only ─────────
            if (t.WhatId != null) {
                String whatIdPrefix = String.valueOf(t.WhatId).substring(0, 3);
                
                if (whatIdPrefix == '001') {
                    accountIds.add(t.WhatId);
                } else if (whatIdPrefix == '006') {
                    opportunityIds.add(t.WhatId);
                }
            }
            
            if (Trigger.isUpdate) {
                Task oldTask = Trigger.oldMap.get(t.Id);
                if (t.ActivityDate           != oldTask.ActivityDate
                    || t.Visit_Start_Time__c != oldTask.Visit_Start_Time__c
                    || t.Visit_End_Time__c   != oldTask.Visit_End_Time__c
                    || t.WhatId              != oldTask.WhatId) {
                    taskIdsToCheck.add(t.Id);
                }
            }
        }
    }
    
    // ─── Exit early if nothing to process ─────────────────────────────────
    if (ownerIds.isEmpty()) return;
    
    // ─── Step 2: Query existing Events linked to Tasks ─────────────────────
    Map<Id, Event> existingEventsMap = new Map<Id, Event>();
    if (!taskIdsToCheck.isEmpty()) {
        for (Event e : [
            SELECT Id, 
                   Task_Id__c, 
                   Subject, 
                   StartDateTime, 
                   EndDateTime, 
                   OwnerId
            FROM   Event
            WHERE  Task_Id__c IN :taskIdsToCheck
        ]) {
            existingEventsMap.put(e.Task_Id__c, e);
        }
    }
    
    // ─── Step 3: Query Users for Timezone ─────────────────────────────────
    Map<Id, User> userMap = new Map<Id, User>([
        SELECT Id, 
               TimeZoneSidKey
        FROM   User
        WHERE  Id IN :ownerIds
    ]);
    
    // ─── Step 4: Query Account and Opportunity Names ───────────────────────
    Map<Id, String> whatIdNameMap = new Map<Id, String>();
    
    if (!accountIds.isEmpty()) {
        for (Account a : [
            SELECT Id, 
                   Name 
            FROM   Account 
            WHERE  Id IN :accountIds
        ]) {
            whatIdNameMap.put(a.Id, a.Name);
        }
    }
    
    if (!opportunityIds.isEmpty()) {
        for (Opportunity o : [
            SELECT Id, 
                   Name 
            FROM   Opportunity 
            WHERE  Id IN :opportunityIds
        ]) {
            whatIdNameMap.put(o.Id, o.Name);
        }
    }
    
    // ─── Step 5: Loop through Tasks and build Events ───────────────────────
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
                && t.Visit_End_Time__c   == oldTask.Visit_End_Time__c
                && t.WhatId              == oldTask.WhatId) {
                continue;
            }
        }
        
        // ─── Step 6: Build Event Subject ───────────────────────────────────
        String eventSubject;
        
        if (t.WhatId != null && whatIdNameMap.containsKey(t.WhatId)) {
            // ── Account or Opportunity linked → "Name - Task Subject" ───────
            eventSubject = whatIdNameMap.get(t.WhatId) + ' - ' + t.Subject;
        } else {
            // ── No WhatId or unrecognized object → Task Subject only ─────────
            eventSubject = t.Subject;
        }
        
        // ─── Step 7: Get User Timezone from Map ────────────────────────────
        User     u  = userMap.get(t.OwnerId);
        TimeZone tz = TimeZone.getTimeZone(
            u != null ? u.TimeZoneSidKey : 'UTC'
        );
        
        // ─── Step 8: Build DateTime ────────────────────────────────────────
        DateTime startDT = DateTime.newInstance(
            t.ActivityDate,
            t.Visit_Start_Time__c
        );
        DateTime endDT = DateTime.newInstance(
            t.ActivityDate,
            t.Visit_End_Time__c
        );
        
        // ─── Step 9: Insert or Update Event ───────────────────────────────
        if (Trigger.isInsert) {
            
            // ── Create New Event ───────────────────────────────────────────
            Event e         = new Event();
            e.Subject       = eventSubject;
            e.StartDateTime = startDT;
            e.EndDateTime   = endDT;
            e.OwnerId       = t.OwnerId;
            e.Task_Id__c    = t.Id;
            eventsToCreate.add(e);
            
        } else if (Trigger.isUpdate) {
            
            if (existingEventsMap.containsKey(t.Id)) {
                
                // ── Update Existing Event ──────────────────────────────────
                Event existingEvent         = existingEventsMap.get(t.Id);
                existingEvent.Subject       = eventSubject;
                existingEvent.StartDateTime = startDT;
                existingEvent.EndDateTime   = endDT;
                existingEvent.OwnerId       = t.OwnerId;
                eventsToUpdate.add(existingEvent);
                
            } else {
                
                // ── No Event Found → Create New ────────────────────────────
                Event e         = new Event();
                e.Subject       = eventSubject;
                e.StartDateTime = startDT;
                e.EndDateTime   = endDT;
                e.OwnerId       = t.OwnerId;
                e.Task_Id__c    = t.Id;
                eventsToCreate.add(e);
            }
        }
    }
    
    // ─── Step 10: DML Operations ───────────────────────────────────────────
    if (!eventsToCreate.isEmpty()) {
        insert eventsToCreate;
    }
    if (!eventsToUpdate.isEmpty()) {
        update eventsToUpdate;
    }
}