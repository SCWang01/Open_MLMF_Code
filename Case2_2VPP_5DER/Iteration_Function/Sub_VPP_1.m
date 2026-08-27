function solution_1=Sub_VPP_1(x_2, epis,parameter)
    FV=parameter.FV;    CV=parameter.CV;  Switching=parameter.Switching;IV=parameter.IV; Sc=parameter.Sc;
    belong_1=[1,-1,1,1,-1];belong_2=[-1,1,-1,-1,1];
    solution_1=struct();
    F=[];
    x_1=sdpvar(1,1);
    y_leave=sdpvar(5,1);
    mu_l=sdpvar(5,1);
    mu_h=sdpvar(5,1);
    M=1e3;
    K=binvar(5,2);
    %box constraint
    F=[F 0<=y_leave<=1];
    F=[F mu_l>=0];
    F=[F mu_h>=0];
    F=[F 0<=x_1<=1];
    %DER belong to VPP
    for i=1:5
    F=[F epis*(2*y_leave(i)-1)-mu_l(i)+mu_h(i)+belong_1(i)*((1-x_1)*FV(i,1)-CV(i,1))+belong_2(i)*((1-x_2)*FV(i,2)-CV(i,2))==0];
    end
    %big-M method
    for i=1:5
        F=[F y_leave(i)<=M*K(i,1)];
        F=[F mu_l(i)<=M*(1-K(i,1))];
        F=[F 1-y_leave(i)<=M*K(i,2)];
        F=[F mu_h(i)<=M*(1-K(i,2))];
    end
    ops=sdpsettings('solver','gurobi');
    obj=x_1*(IV(1)+Sc(1,:)*y_leave)+Switching(1,:)*y_leave;
    %obj=(IV(1)+Sc(1,:)*y_leave);%+Switching(1,:)*y_leave;
    optimize(F,-obj,ops);  
    deviation=zeros(5,1);
    for i=1:5
        deviation(i)=double(belong_1(i)*((1-x_1)*FV(i,1)-CV(i,1))+belong_2(i)*((1-x_2)*FV(i,2)-CV(i,2)));
    end
    for i=1:5
        test(i)=double(((1-x_2)*FV(i,2)-CV(i,2)));
    end
    solution_1.obj=double(obj);
    solution_1.x_1=double(x_1);
    solution_1.y_leave=double(y_leave);
    solution_1.mu_l=double(mu_l);
    solution_1.mu_h=double(mu_h);
    solution_1.deviation=deviation;
end