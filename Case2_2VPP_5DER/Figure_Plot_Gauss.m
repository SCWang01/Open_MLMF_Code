% 加载数据
load('Solution_Record\Solution_For_Paper_MLMF_2VPP.mat');

% 截取数据（从初始值 x_1 = x_2 = 0.5 开始）
data_plot = [0.5, 0.5; storage(1:5000, :)];
iterations = 5000;

% 1. 创建画布
figure('Color', 'w'); 

% 2. 绘制曲线
% 绘制 VPP_1，红色实线
plot(0:iterations, data_plot(:, 1), 'r-', 'LineWidth', 1.5);
hold on; 
% 绘制 VPP_2，蓝色实线
plot(0:iterations, data_plot(:, 2), 'b-', 'LineWidth', 1.5);

% 3. 全局字体与坐标轴设置
% 设置坐标轴本身的数字字体、大小，以及去掉边框
set(gca, 'FontName', 'Times New Roman', 'FontSize', 15, 'TickDir', 'out', 'Box', 'off');

% 4. 标签与标题
% 注意：此处直接指定了 FontName 和 FontSize
xlabel('Iterations', 'FontName', 'Times New Roman', 'FontSize', 15,'FontWeight','bold');
ylabel('Decision Value', 'FontName', 'Times New Roman', 'FontSize', 15,'FontWeight','bold');
%title('VPP Decision', 'FontName', 'Times New Roman', 'FontSize', 14,'FontWeight','bold');

% 5. 图例设置
lgd = legend('VPP 1 Decision', 'VPP 2 Decision', 'Location', 'best');
set(lgd, 'FontName', 'Times New Roman', 'FontSize', 15);

% 6. 开启网格
set(gca,'TickDir','in')
% 6. 开启网格
grid on;box on;

% 7. 导出 SVG 到 Figs 文件夹
exportgraphics(gcf, fullfile('Figs', 'VPP_Decision.svg'), 'ContentType', 'vector');
disp('Decision plot generated successfully.');
