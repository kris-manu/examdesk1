export type Role='admin'|'student';
export type Option={id:string;label:string;text:string;};
export type Question={id:string;paper_id:string;question_no:number;prompt:string;explanation:string|null;options:Option[];correct_option_id:string|null;subject?:string|null};
export type Paper={id:string;title:string;exam_name:string|null;year:number|null;description:string|null;status:'draft'|'review'|'published'|'archived';duration_minutes:number;total_marks:number;negative_marks:number;question_count?:number};
