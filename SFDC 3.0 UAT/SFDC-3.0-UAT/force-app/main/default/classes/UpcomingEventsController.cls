public without sharing class UpcomingEventsController {
    @AuraEnabled(cacheable=true)
    public static List<EventWrapper> getUpcomingEvents(Integer limitSize) {
    Integer lim = (limitSize != null && limitSize > 0) ? limitSize : 50;
	 List<Event> events = [
        SELECT Id, Subject, StartDateTime, EndDateTime, IsAllDayEvent
        FROM Event
        WHERE OwnerId = :UserInfo.getUserId()
          AND StartDateTime >= :System.now()
          AND IsDeleted = false
        ORDER BY StartDateTime ASC
        LIMIT :lim
    ];

    List<EventWrapper> results = new List<EventWrapper>();
    for (Event e : events) {
        results.add(new EventWrapper(e));
    }
    return results;
}

public class EventWrapper {
    @AuraEnabled public Id Id { get; set; }
    @AuraEnabled public String Subject { get; set; }
    @AuraEnabled public Datetime StartDateTime { get; set; }
    @AuraEnabled public Datetime EndDateTime { get; set; }
    @AuraEnabled public Boolean IsAllDayEvent { get; set; }

    public EventWrapper() {}
    public EventWrapper(Event e) {
        Id = e.Id;
        Subject = e.Subject;
        StartDateTime = e.StartDateTime;
        EndDateTime = e.EndDateTime;
        IsAllDayEvent = e.IsAllDayEvent;
    }
}
}