@IsTest
public class upcomingEventsControllerTest {

	@IsTest
    
	public static void setup_data()
    {
		Datetime nowDt = System.now();
        Event e1=new Event(
            Subject='Test Event for Test Class',
            StartDateTime=nowDt.addDays(1),
            EndDateTime=nowDt.addDays(1).addHours(1),
            IsAllDayEvent=false
        );

		Event e2=new Event(
            Subject='Test Event 2 for Test Class',
            StartDateTime=nowDt.addDays(2),
            EndDateTime=nowDt.addDays(2).addHours(1),
            IsAllDayEvent=false
        );
        
        insert e1;
        insert e2;
		
		Test.startTest();
    // Limit = 1, should return the earliest upcoming event
    List<UpcomingEventsController.EventWrapper> limited =
        UpcomingEventsController.getUpcomingEvents(1);
    Test.stopTest();


    }

}