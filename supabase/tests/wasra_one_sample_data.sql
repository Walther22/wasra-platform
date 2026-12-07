create table public."ClubT" ("CLUBID" bigint primary key, "Club_Name" text, "Incorporated" boolean, "MCID" text);
create table public."memberT" ("MEMID" bigint, "EntryDate" text, "Membership No_OldDB" bigint, "Surname" text, "Mid_Nam" text, "Given Name" text, "Club No" bigint, "DOB" text, "Sex" bigint);
create table public."PaidT" ("ID" bigint, "FKMemID" bigint, "Mtype" text, "FKFYID" bigint, "CommiteeApproval" text, "ANote" text, "EntryDate" text, "CardPrinted" text, "FKMemTypID" text, "NIFSigned" text, "TRA_TC" text, "WASRA_TC" text);
insert into public."ClubT" values (1,'WA Smallbore Precision Shooters',true,'1'),(2,'Kalamunda Smallbore Rifle Club',true,'2'),(3,'Some Country Club',true,'3');
insert into public."memberT" values
 (1,null,null,null,null,null,null,null,null),
 (2,null,null,'  ',null,null,null,null,null),
 (100,null,null,'Ames','J','Alice',1,'15/03/1970',2),
 (200,null,null,'Brown',null,'Bob',2,'1965-07-01 00:00:00',1),
 (300,null,null,'Cole',null,'Cat',3,'31/02/1980',2),
 (400,null,null,'Dunn',null,'Dan',99,'garbage',1);
insert into public."PaidT" values
 (1,100,'Senior',3,'Y',null,'01/02/2026','Yes',null,'-1','True','N'),
 (2,100,'Senior',3,'Y','later row','02/02/2026','No',null,'0','True','Y'),
 (3,200,'Junior',2,null,null,'2025-02-01',null,null,null,null,null),
 (4,2,'Senior',3,null,null,null,null,null,null,null,null);
insert into public."PaidT" values (5,200,'Senior',null,null,null,null,null,null,null,null,null);
