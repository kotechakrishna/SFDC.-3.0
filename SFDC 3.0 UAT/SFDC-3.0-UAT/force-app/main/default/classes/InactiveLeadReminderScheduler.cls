public class InactiveLeadReminderScheduler implements Schedulable{
    public void execute(SchedulableContext sc) {
    //Run batch daily at 11:30 AM
    
    EmailServiceBatch b = new EmailServiceBatch();
    database.executebatch(b);
    }

    public static void scheduleaDailyBatch(){
        Email_Service__mdt data = Email_Service__mdt.getInstance(Constant.CRON_EXP);
        String cronExpression = data.Cron_Expression__c;
        InactiveLeadReminderScheduler scheduler = new InactiveLeadReminderScheduler();
        system.schedule('Retry Inactive Laeds Reminder Batch', cronExpression, scheduler);
    }
}